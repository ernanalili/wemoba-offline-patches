using namespace Mono.Cecil
using namespace Mono.Cecil.Cil

param([Parameter(Mandatory)][ModuleDefinition] $game)

function Find-Method($type, $name) {
    $matches = $game.GetType($type).Methods.Where({$_.Name -eq $name})
    if ($matches.Count -ne 1) { throw "Unexpected method count for $type.$name" }
    $matches[0]
}

$hero = $game.GetType('Moba.BattleHero')
$init = Find-Method 'Moba.BattleHero' 'Init'
$baseInit = @($init.Body.Instructions.Where({$_.Operand.FullName -like 'System.Void Moba.BattleActor::Init(*'}))
if ($baseInit.Count -ne 1) { throw 'Unexpected hero initialization path' }

$gameType = Find-Method 'Moba.MobaGameType' 'get_gameType'
$difficulty = Find-Method 'Moba.AIBattleSetting' 'GetBevAI_LVL'
$ownerBattle = Find-Method 'Moba.BattleActor' 'get_OwnerBattle'
$isPlayerTeam = Find-Method 'Moba.BattleUitls' 'IsPlayerTeam'
$actorInfo = $game.GetType('Moba.BattleActor').Fields.Where({$_.Name -eq 'actorInfo'})[0]
$attributes = $game.GetType('MAMI_Logic.ActorInfo').Fields.Where({$_.Name -eq 'attrib'})[0]
$increase = Find-Method 'MAMI_Logic.ActorAttribute' 'IncAttrMul'
$getValue = Find-Method 'MAMI_Logic.ActorAttribute' 'GetAttr'
$setBase = Find-Method 'MAMI_Logic.ActorAttribute' 'SetAttrBase'

# Add the modifier at hero creation. Subsequent level growth and respawn use
# the native attribute store and never call this initialization hook.
$boost = [MethodDefinition]::new('ApplyHardEnemyStats', [MethodAttributes]'Private, HideBySig', $game.TypeSystem.Void)
$hero.Methods.Add($boost)
$boost.Body.InitLocals = $true
$stats = [VariableDefinition]::new($attributes.FieldType)
$boost.Body.Variables.Add($stats)
$il = $boost.Body.GetILProcessor()
$done = $il.Create([OpCodes]::Ret)
$il.Emit([OpCodes]::Call, $gameType)
$il.Emit([OpCodes]::Brtrue, $done)
$il.Emit([OpCodes]::Call, $difficulty)
$il.Emit([OpCodes]::Ldc_I4_1)
$il.Emit([OpCodes]::Bne_Un, $done)
$il.Emit([OpCodes]::Ldarg_0)
$il.Emit([OpCodes]::Call, $ownerBattle)
$il.Emit([OpCodes]::Isinst, $game.GetType('Moba.PVCMobaBattle'))
$il.Emit([OpCodes]::Brfalse, $done)
$il.Emit([OpCodes]::Ldarg_0)
$il.Emit([OpCodes]::Call, $isPlayerTeam)
$il.Emit([OpCodes]::Brtrue, $done)
$il.Emit([OpCodes]::Ldarg_0)
$il.Emit([OpCodes]::Ldfld, $actorInfo)
$il.Emit([OpCodes]::Ldfld, $attributes)
$il.Emit([OpCodes]::Stloc, $stats)
# Native attributes 2, 8 and 23 are max HP, physical attack and ability power.
foreach ($attribute in 2, 8, 23) {
    $il.Emit([OpCodes]::Ldloc, $stats)
    $il.Emit([OpCodes]::Ldc_I4, [int]$attribute)
    $il.Emit([OpCodes]::Ldc_I4, [int]1000)
    $il.Emit([OpCodes]::Callvirt, $increase)
}
# Heroes spawn with current HP equal to their effective maximum.
$il.Emit([OpCodes]::Ldloc, $stats)
$il.Emit([OpCodes]::Ldc_I4_1)
$il.Emit([OpCodes]::Ldloc, $stats)
$il.Emit([OpCodes]::Ldc_I4_2)
$il.Emit([OpCodes]::Callvirt, $getValue)
$il.Emit([OpCodes]::Callvirt, $setBase)
$il.Append($done)

$il = $init.Body.GetILProcessor()
$loadHero = $il.Create([OpCodes]::Ldarg_0)
$il.InsertAfter($baseInit[0], $loadHero)
$il.InsertAfter($loadHero, $il.Create([OpCodes]::Call, $boost))
