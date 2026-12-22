using namespace Mono.Cecil
using namespace Mono.Cecil.Cil

param([Parameter(Mandatory)][ModuleDefinition] $game)

$hero = $game.GetType('Moba.BattleHero')
$boost = $hero.Methods.Where({$_.Name -eq 'ApplyHardEnemyStats'})[0]
$instructions = $boost.Body.Instructions
$difficulty = $instructions.Where({$_.Operand.Name -eq 'GetBevAI_LVL'})[0]
$bound = $difficulty.Next
$guard = $bound.Next
$adds = @($instructions.Where({$_.Operand.Name -eq 'IncAttrMul'}))
if ($bound.OpCode.Code -ne [Code]::Ldc_I4_1 -or $guard.OpCode.Code -ne [Code]::Bne_Un -or
    $adds.Count -ne 3 -or @($adds.Where({$_.Previous.Operand -ne 1000})).Count -ne 0) {
    throw 'Unexpected V51 difficulty modifier'
}

$selectedDifficulty = [VariableDefinition]::new($game.TypeSystem.Int32)
$bonus = [VariableDefinition]::new($game.TypeSystem.Int32)
$boost.Body.Variables.Add($selectedDifficulty)
$boost.Body.Variables.Add($bonus)
$il = $boost.Body.GetILProcessor()
$saveDifficulty = $il.Create([OpCodes]::Stloc, $selectedDifficulty)
$il.InsertAfter($difficulty, $saveDifficulty)
$il.InsertAfter($saveDifficulty, $il.Create([OpCodes]::Ldloc, $selectedDifficulty))
$guard.OpCode = [OpCodes]::Bgt_Un
# The selection uses ordinary = 0 and hard = 1. Each step adds 500 basis points.
$cursor = $guard
foreach ($instruction in @(
    $il.Create([OpCodes]::Ldloc, $selectedDifficulty)
    $il.Create([OpCodes]::Ldc_I4_1)
    $il.Create([OpCodes]::Add)
    $il.Create([OpCodes]::Ldc_I4, [int]500)
    $il.Create([OpCodes]::Mul)
    $il.Create([OpCodes]::Stloc, $bonus)
)) {
    $il.InsertAfter($cursor, $instruction)
    $cursor = $instruction
}
foreach ($add in $adds) {
    $add.Previous.OpCode = [OpCodes]::Ldloc
    $add.Previous.Operand = $bonus
}
$boost.Name = 'ApplyEnemyDifficultyStats'
