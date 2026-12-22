using namespace Mono.Cecil
using namespace Mono.Cecil.Cil

param([Parameter(Mandatory)][ModuleDefinition] $game)

function Find-Method($type, $name) {
    $matches = $game.GetType($type).Methods.Where({$_.Name -eq $name})
    if ($matches.Count -ne 1) { throw "Unexpected method count for $type.$name" }
    $matches[0]
}

function Find-Reference($method, $name) {
    $reference = $method.Body.Instructions.Where({$_.Operand.Name -eq $name}) | Select-Object -First 1
    if (!$reference) { throw "Missing reference $name in $($method.FullName)" }
    $reference.Operand
}

$hud = $game.GetType('GamePlayPVE')
$challenge = Find-Method 'GodxModesLocal' 'ChallengeActive'
$initializePortrait = Find-Method 'GamePlayPVE' 'PlayerPostInit'
$eventCallback = Find-Method 'GamePlayPVE' 'InitializeLocalChallengePortraits'
$update = Find-Method 'GamePlayPVE' 'Update'
$getPlayer = Find-Method 'Moba.BattleUitls' 'GetControlPlayer'
$getActors = Find-Reference $initializePortrait 'GetActorList'
$getItem = Find-Reference $initializePortrait 'get_Item'
$getCount = Find-Reference $initializePortrait 'get_Count'
$actorInfo = Find-Reference $initializePortrait 'actorInfo'
$slots = Find-Reference $initializePortrait 'PVEHeroList'
$getGameObject = Find-Reference $initializePortrait 'get_gameObject'
$setActive = Find-Reference $initializePortrait 'SetActive'
$exists = Find-Reference (Find-Method 'UIGamePVEHeroItem' 'Start') 'op_Implicit'
$isActive = Find-Reference (Find-Method 'UIGamePVEHeroItem' 'Start') 'get_activeSelf'

# Other adventures still receive the native initialization callback.
# In offline challenge, the asynchronous HUD and the roster meet in Update.
$eventCallback.Body = [MethodBody]::new($eventCallback)
$il = $eventCallback.Body.GetILProcessor()
$done = $il.Create([OpCodes]::Ret)
$il.Emit([OpCodes]::Call, $challenge)
$il.Emit([OpCodes]::Brtrue, $done)
$il.Emit([OpCodes]::Ldarg_0)
$il.Emit([OpCodes]::Ldarg_1)
$il.Emit([OpCodes]::Call, $initializePortrait)
$il.Append($done)

$boundPlayer = [FieldDefinition]::new('challengePortraitPlayer', [FieldAttributes]::Private, $getPlayer.ReturnType)
$hud.Fields.Add($boundPlayer)
$bind = [MethodDefinition]::new('BindChallengePortraitsWhenReady', [MethodAttributes]'Private,HideBySig', $game.TypeSystem.Void)
$hud.Methods.Add($bind)
$bind.Body.InitLocals = $true
$player = [VariableDefinition]::new($getPlayer.ReturnType)
$actors = [VariableDefinition]::new($getActors.ReturnType)
$index = [VariableDefinition]::new($game.TypeSystem.Int32)
$slot = [VariableDefinition]::new($game.GetType('UIGamePVEHeroItem'))
$portrait = [VariableDefinition]::new($setActive.DeclaringType)
foreach ($variable in $player, $actors, $index, $slot, $portrait) { $bind.Body.Variables.Add($variable) }

$il = $bind.Body.GetILProcessor()
$done = $il.Create([OpCodes]::Ret)
$rememberPlayer = $il.Create([OpCodes]::Ldarg_0)
$loop = $il.Create([OpCodes]::Ldarg_0)
$next = $il.Create([OpCodes]::Ldloc, $index)
$check = $il.Create([OpCodes]::Ldloc, $index)

$il.Emit([OpCodes]::Call, $challenge)
$il.Emit([OpCodes]::Brfalse, $done)
$il.Emit([OpCodes]::Call, $getPlayer)
$il.Emit([OpCodes]::Stloc, $player)
$il.Emit([OpCodes]::Ldloc, $player)
$il.Emit([OpCodes]::Brfalse, $done)
$il.Emit([OpCodes]::Ldloc, $player)
$il.Emit([OpCodes]::Ldarg_0)
$il.Emit([OpCodes]::Ldfld, $boundPlayer)
$il.Emit([OpCodes]::Beq, $done)
$il.Emit([OpCodes]::Ldarg_0)
$il.Emit([OpCodes]::Ldfld, $slots)
$il.Emit([OpCodes]::Brfalse, $done)
$il.Emit([OpCodes]::Ldloc, $player)
$il.Emit([OpCodes]::Callvirt, $getActors)
$il.Emit([OpCodes]::Stloc, $actors)
$il.Emit([OpCodes]::Ldloc, $actors)
$il.Emit([OpCodes]::Callvirt, $getCount)
$il.Emit([OpCodes]::Brfalse, $done)
$il.Emit([OpCodes]::Ldc_I4_0)
$il.Emit([OpCodes]::Stloc, $index)
$il.Emit([OpCodes]::Br, $check)

$il.Append($loop)
$il.Emit([OpCodes]::Ldfld, $slots)
$il.Emit([OpCodes]::Ldloc, $index)
$il.Emit([OpCodes]::Ldelem_Ref)
$il.Emit([OpCodes]::Stloc, $slot)
$il.Emit([OpCodes]::Ldloc, $slot)
$il.Emit([OpCodes]::Call, $exists)
$il.Emit([OpCodes]::Brfalse, $next)
$il.Emit([OpCodes]::Ldarg_0)
$il.Emit([OpCodes]::Ldloc, $actors)
$il.Emit([OpCodes]::Ldloc, $index)
$il.Emit([OpCodes]::Callvirt, $getItem)
$il.Emit([OpCodes]::Ldfld, $actorInfo)
$il.Emit([OpCodes]::Call, $initializePortrait)

# An initially inactive portrait can hide itself in Awake during its
# first SetActive call. Its next activation keeps the native slot visible.
$il.Emit([OpCodes]::Ldloc, $slot)
$il.Emit([OpCodes]::Callvirt, $getGameObject)
$il.Emit([OpCodes]::Stloc, $portrait)
$il.Emit([OpCodes]::Ldloc, $portrait)
$il.Emit([OpCodes]::Callvirt, $isActive)
$il.Emit([OpCodes]::Brtrue, $next)
$il.Emit([OpCodes]::Ldloc, $portrait)
$il.Emit([OpCodes]::Ldc_I4_1)
$il.Emit([OpCodes]::Callvirt, $setActive)

$il.Append($next)
$il.Emit([OpCodes]::Ldc_I4_1)
$il.Emit([OpCodes]::Add)
$il.Emit([OpCodes]::Stloc, $index)
$il.Append($check)
$il.Emit([OpCodes]::Ldloc, $actors)
$il.Emit([OpCodes]::Callvirt, $getCount)
$il.Emit([OpCodes]::Bge, $rememberPlayer)
$il.Emit([OpCodes]::Ldloc, $index)
$il.Emit([OpCodes]::Ldarg_0)
$il.Emit([OpCodes]::Ldfld, $slots)
$il.Emit([OpCodes]::Ldlen)
$il.Emit([OpCodes]::Conv_I4)
$il.Emit([OpCodes]::Blt, $loop)

$il.Append($rememberPlayer)
$il.Emit([OpCodes]::Ldloc, $player)
$il.Emit([OpCodes]::Stfld, $boundPlayer)
$il.Append($done)

$il = $update.Body.GetILProcessor()
$entry = $update.Body.Instructions[0]
$il.InsertBefore($entry, $il.Create([OpCodes]::Ldarg_0))
$il.InsertBefore($entry, $il.Create([OpCodes]::Call, $bind))
