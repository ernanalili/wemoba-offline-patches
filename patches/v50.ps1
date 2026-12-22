using namespace Mono.Cecil
using namespace Mono.Cecil.Cil

param([Parameter(Mandatory)][ModuleDefinition] $game)

function Find-Method($type, $name) {
    $matches = $game.GetType($type).Methods.Where({$_.Name -eq $name})
    if ($matches.Count -ne 1) { throw "Unexpected method count for $type.$name" }
    $matches[0]
}

function Find-Reference($method, $name) {
    $references = @($method.Body.Instructions.Where({$_.Operand.Name -eq $name}))
    if ($references.Count -eq 0) { throw "Missing reference $name in $($method.FullName)" }
    $references[0].Operand
}

$hud = $game.GetType('GamePlayPVE')
$initializePortrait = Find-Method 'GamePlayPVE' 'PlayerPostInit'
$localBinding = Find-Method 'GodxModesLocal' 'LocalBinding'
$getControlPlayer = Find-Method 'Moba.BattleUitls' 'GetControlPlayer'
$getActorList = Find-Reference $initializePortrait 'GetActorList'
$getItem = Find-Reference $initializePortrait 'get_Item'
$getCount = Find-Reference $initializePortrait 'get_Count'
$actorInfo = Find-Reference $initializePortrait 'actorInfo'
$core = Find-Reference $initializePortrait 'instance'
$coreMode = Find-Reference $initializePortrait 'gameType'

# The local driver announces only the lead hero. Complete the existing HUD
# initialization without notifying listeners that track only the lead hero.
$callback = [MethodDefinition]::new('InitializeLocalChallengePortraits', [MethodAttributes]::Private, $game.TypeSystem.Void)
$callback.Parameters.Add([ParameterDefinition]::new('leadHero', [ParameterAttributes]::None, $initializePortrait.Parameters[0].ParameterType))
$hud.Methods.Add($callback)
$callback.Body.InitLocals = $true
$player = [VariableDefinition]::new($getControlPlayer.ReturnType)
$actors = [VariableDefinition]::new($getActorList.ReturnType)
$index = [VariableDefinition]::new($game.TypeSystem.Int32)
foreach ($variable in $player, $actors, $index) { $callback.Body.Variables.Add($variable) }

$il = $callback.Body.GetILProcessor()
$done = $il.Create([OpCodes]::Ret)
$testIndex = $il.Create([OpCodes]::Ldloc, $index)
$loop = $il.Create([OpCodes]::Ldarg_0)
$il.Emit([OpCodes]::Ldarg_0)
$il.Emit([OpCodes]::Ldarg_1)
$il.Emit([OpCodes]::Call, $initializePortrait)
$il.Emit([OpCodes]::Ldsfld, $core)
$il.Emit([OpCodes]::Ldfld, $coreMode)
$il.Emit([OpCodes]::Ldc_I4_4)
$il.Emit([OpCodes]::Bne_Un, $done)
$il.Emit([OpCodes]::Call, $localBinding)
$il.Emit([OpCodes]::Brfalse, $done)
$il.Emit([OpCodes]::Call, $getControlPlayer)
$il.Emit([OpCodes]::Stloc, $player)
$il.Emit([OpCodes]::Ldloc, $player)
$il.Emit([OpCodes]::Brfalse, $done)
$il.Emit([OpCodes]::Ldloc, $player)
$il.Emit([OpCodes]::Callvirt, $getActorList)
$il.Emit([OpCodes]::Stloc, $actors)
$il.Emit([OpCodes]::Ldc_I4_1)
$il.Emit([OpCodes]::Stloc, $index)
$il.Emit([OpCodes]::Br, $testIndex)
$il.Append($loop)
$il.Emit([OpCodes]::Ldloc, $actors)
$il.Emit([OpCodes]::Ldloc, $index)
$il.Emit([OpCodes]::Callvirt, $getItem)
$il.Emit([OpCodes]::Ldfld, $actorInfo)
$il.Emit([OpCodes]::Call, $initializePortrait)
$il.Emit([OpCodes]::Ldloc, $index)
$il.Emit([OpCodes]::Ldc_I4_1)
$il.Emit([OpCodes]::Add)
$il.Emit([OpCodes]::Stloc, $index)
$il.Append($testIndex)
$il.Emit([OpCodes]::Ldloc, $actors)
$il.Emit([OpCodes]::Callvirt, $getCount)
$il.Emit([OpCodes]::Blt, $loop)
$il.Append($done)

foreach ($name in 'Awake', 'OnDestroy') {
    $listener = Find-Method 'GamePlayPVE' $name
    $hook = @($listener.Body.Instructions.Where({
        $_.OpCode.Code -eq [Code]::Ldftn -and $_.Operand.FullName -eq $initializePortrait.FullName
    }))
    if ($hook.Count -ne 1) { throw "Unexpected PlayerPostInit callback in $name" }
    $hook[0].Operand = $callback
}
