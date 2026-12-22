using namespace Mono.Cecil
using namespace Mono.Cecil.Cil

param([Parameter(Mandatory)][ModuleDefinition] $game)

$arena = $game.GetType('LocalArena18')
$lineup = $arena.Methods.Where({$_.Name -eq 'Lineup'})[0]
$challenge = $arena.Methods.Where({$_.Name -eq 'Challenge'})[0]
$readSkin = $game.GetType('HeroSkinMgr').Methods.Where({$_.Name -eq 'GetUseSkinId'})[0]

$calls = @($challenge.Body.Instructions.Where({$_.Operand.FullName -eq $lineup.FullName}))
$slotWrite = @($lineup.Body.Instructions.Where({$_.OpCode.Code -eq [Code]::Stelem_I4}))
if ($calls.Count -ne 2 -or $calls[0].Next.Operand.Name -ne 'stTeamA' -or
    $calls[1].Next.Operand.Name -ne 'stTeamB' -or $slotWrite.Count -ne 1) {
    throw 'Unexpected offline arena lineup layout'
}

$heroList = $lineup.Body.Instructions.Where({$_.Operand.Name -eq 'HeroList'})[0].Operand
$protocolTeamPlayer = $game.GetType('Moba.ArenaBattleCreator').Methods.Where({
    $_.Name -eq 'BeginCreateBattle'
})[0].Body.Instructions.Where({$_.Operand.Name -eq 'SkinList'})[0].Operand
if ($protocolTeamPlayer.DeclaringType.FullName -ne $heroList.DeclaringType.FullName) {
    throw 'Unexpected arena skin field'
}

$lineup.Parameters.Add([ParameterDefinition]::new('usePlayerSkins', [ParameterAttributes]::None, $game.TypeSystem.Boolean))
$il = $challenge.Body.GetILProcessor()
$il.InsertBefore($calls[0], $il.Create([OpCodes]::Ldc_I4_1))
$il.InsertBefore($calls[1], $il.Create([OpCodes]::Ldc_I4_0))

# Fill the original SkinList at the same slot as HeroList for the player's team.
# The arena creator already copies SkinList into the model creation parameters.
$il = $lineup.Body.GetILProcessor()
$nextSlot = $slotWrite[0].Next
foreach ($instruction in @(
    $il.Create([OpCodes]::Ldarg_2)
    $il.Create([OpCodes]::Brfalse_S, $nextSlot)
    $il.Create([OpCodes]::Ldloc_1)
    $il.Create([OpCodes]::Ldfld, $protocolTeamPlayer)
    $il.Create([OpCodes]::Ldloc_2)
    $il.Create([OpCodes]::Ldarg_0)
    $il.Create([OpCodes]::Ldloc_2)
    $il.Create([OpCodes]::Ldelem_I4)
    $il.Create([OpCodes]::Call, $readSkin)
    $il.Create([OpCodes]::Stelem_I4)
)) {
    $il.InsertBefore($nextSlot, $instruction)
}
