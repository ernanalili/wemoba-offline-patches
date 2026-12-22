using namespace Mono.Cecil
using namespace Mono.Cecil.Cil

param([Parameter(Mandatory)][ModuleDefinition] $game)

function Find-Method($type, $name) {
    $matches = $game.GetType($type).Methods.Where({$_.Name -eq $name})
    if ($matches.Count -ne 1) { throw "Unexpected method count for $type.$name" }
    return $matches[0]
}

# The same game tables continue to supply the flat, per-level and capped bonuses.
# A local versus gem write must add to the stored base so bonuses from hooks and
# multipliers remain separate.
$heroData = Find-Method 'MAMI_Logic.HeroData' 'InitHeroDataStoneAttibute'
$actorInfo = Find-Method 'MAMI_Logic.ActorInfo' 'InitHeroDataStoneAttibute'
$readBase = Find-Method 'MAMI_Logic.ActorAttribute' 'GetAttrBase'
$readEffective = Find-Method 'MAMI_Logic.ActorAttribute' 'GetAttrValue'
$isFire = Find-Method 'Moba.BattleUitls' 'IsUNLIMITED'
$isLocalVersus = Find-Method 'VersusStones39' 'Applies'
$reader = Find-Method 'MAMI_Logic.ActorInfo' 'ReadBaseForUnlimitedGemGrowth'
$reader.Name = 'ReadForLocalVersusGemGrowth'
$reader.IsAssembly = $true
$reader.Parameters.Add([ParameterDefinition]::new('actor', [ParameterAttributes]::None, $actorInfo.DeclaringType))
$reader.Body = [MethodBody]::new($reader)
$il = $reader.Body.GetILProcessor()
$base = $il.Create([OpCodes]::Ldarg_0)
$il.Emit([OpCodes]::Ldarg_2)
$il.Emit([OpCodes]::Call, $isLocalVersus)
$il.Emit([OpCodes]::Brtrue, $base)
$il.Emit([OpCodes]::Call, $isFire)
$il.Emit([OpCodes]::Brtrue, $base)
$il.Emit([OpCodes]::Ldarg_0)
$il.Emit([OpCodes]::Ldarg_1)
$il.Emit([OpCodes]::Callvirt, $readEffective)
$il.Emit([OpCodes]::Ret)
$il.Append($base)
$il.Emit([OpCodes]::Ldarg_1)
$il.Emit([OpCodes]::Callvirt, $readBase)
$il.Emit([OpCodes]::Ret)

foreach ($item in @(@{ Method=$heroData; Reads=1 }, @{ Method=$actorInfo; Reads=2 })) {
    $method = $item.Method
    $reads = @($method.Body.Instructions.Where({
        $_.Operand -is [MethodReference] -and
        ($_.Operand.Name -eq 'GetAttrValue' -or $_.Operand.Name -eq 'ReadForLocalVersusGemGrowth')
    }))
    $writes = @($method.Body.Instructions.Where({$_.Operand.Name -eq 'SetAttrValue'}))
    if ($reads.Count -ne $item.Reads -or $writes.Count -ne 1) {
        throw "Unexpected gem attribute path: $($method.FullName)"
    }
    $il = $method.Body.GetILProcessor()
    foreach ($read in $reads) {
        $il.InsertBefore($read, $il.Create([OpCodes]::Ldarg_1))
        $read.OpCode = [OpCodes]::Call
        $read.Operand = $reader
    }
}
