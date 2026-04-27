[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$EnvironmentUrl,

    [Parameter(Mandatory = $false)]
    [string]$SchemaPath = "../config/clinical-portfolio-schema.json",

    [Parameter(Mandatory = $false)]
    [string]$OutputZip = "../dist/ClinicalPortfolio_unmanaged.zip"
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

function Assert-CommandExists {
    param([string]$Name)

    if (-not (Get-Command $Name -ErrorAction SilentlyContinue)) {
        throw "Command '$Name' was not found. Please install it first."
    }
}

function Invoke-DataverseApi {
    param(
        [ValidateSet("GET", "POST", "PATCH")]
        [string]$Method,
        [string]$Url,
        [hashtable]$Headers,
        $Body = $null
    )

    if ($null -eq $Body) {
        return Invoke-RestMethod -Method $Method -Uri $Url -Headers $Headers
    }

    $payload = $Body | ConvertTo-Json -Depth 50
    return Invoke-RestMethod -Method $Method -Uri $Url -Headers $Headers -Body $payload -ContentType "application/json"
}

function Get-PacBearerToken {
    param([string]$Url)

    $raw = pac auth token --url $Url --output json
    $token = ($raw | ConvertFrom-Json).token

    if ([string]::IsNullOrWhiteSpace($token)) {
        throw "Unable to obtain Dataverse token. Please run: pac auth create --url $Url"
    }

    return $token
}

function Get-LocalizedLabel {
    param([string]$Text)

    return @{ LocalizedLabels = @(@{ Label = $Text; LanguageCode = 1033 }) }
}

function Get-RequiredLevelValue {
    param([bool]$IsRequired)

    if ($IsRequired) { return "ApplicationRequired" }
    return "None"
}

function Ensure-Publisher {
    param(
        $Schema,
        [string]$ApiRoot,
        [hashtable]$Headers
    )

    $prefix = $Schema.solution.publisherPrefix
    $name = $Schema.solution.publisherName

    $query = "$ApiRoot/publishers?$select=publisherid,uniquename&$filter=uniquename eq '$prefix'"
    $existing = Invoke-DataverseApi -Method GET -Url $query -Headers $Headers

    if ($existing.value.Count -gt 0) {
        Write-Host "Publisher exists: $prefix"
        return $existing.value[0].publisherid
    }

    $publisherBody = @{
        uniquename = $prefix
        friendlyname = $name
        customizationprefix = $prefix
        customizationoptionvalueprefix = 10000
    }

    $created = Invoke-DataverseApi -Method POST -Url "$ApiRoot/publishers" -Headers $Headers -Body $publisherBody
    Write-Host "Publisher created: $prefix"
    return $created.publisherid
}

function Ensure-Solution {
    param(
        $Schema,
        [string]$ApiRoot,
        [hashtable]$Headers,
        [string]$PublisherId
    )

    $solutionUniqueName = $Schema.solution.uniqueName
    $query = "$ApiRoot/solutions?$select=solutionid,uniquename&$filter=uniquename eq '$solutionUniqueName'"
    $existing = Invoke-DataverseApi -Method GET -Url $query -Headers $Headers

    if ($existing.value.Count -gt 0) {
        Write-Host "Solution exists: $solutionUniqueName"
        return $existing.value[0].solutionid
    }

    $body = @{
        friendlyname = $Schema.solution.displayName
        uniquename   = $solutionUniqueName
        version      = "1.0.0.0"
        "publisherid@odata.bind" = "/publishers($PublisherId)"
    }

    $created = Invoke-DataverseApi -Method POST -Url "$ApiRoot/solutions" -Headers $Headers -Body $body
    Write-Host "Solution created: $solutionUniqueName"
    return $created.solutionid
}

function New-ColumnMetadata {
    param($Column)

    $requiredLevel = Get-RequiredLevelValue -IsRequired $Column.required
    $displayLabel = Get-LocalizedLabel -Text $Column.schemaName

    switch ($Column.type) {
        "String" {
            return @{
                "@odata.type" = "Microsoft.Dynamics.CRM.StringAttributeMetadata"
                SchemaName = $Column.schemaName
                LogicalName = $Column.logicalName
                RequiredLevel = @{ Value = $requiredLevel }
                MaxLength = [int]$Column.maxLength
                DisplayName = $displayLabel
            }
        }
        "Memo" {
            return @{
                "@odata.type" = "Microsoft.Dynamics.CRM.MemoAttributeMetadata"
                SchemaName = $Column.schemaName
                LogicalName = $Column.logicalName
                RequiredLevel = @{ Value = $requiredLevel }
                MaxLength = [int]$Column.maxLength
                DisplayName = $displayLabel
            }
        }
        "Integer" {
            return @{
                "@odata.type" = "Microsoft.Dynamics.CRM.IntegerAttributeMetadata"
                SchemaName = $Column.schemaName
                LogicalName = $Column.logicalName
                RequiredLevel = @{ Value = $requiredLevel }
                MinValue = [int]$Column.min
                MaxValue = [int]$Column.max
                DisplayName = $displayLabel
            }
        }
        "Decimal" {
            return @{
                "@odata.type" = "Microsoft.Dynamics.CRM.DecimalAttributeMetadata"
                SchemaName = $Column.schemaName
                LogicalName = $Column.logicalName
                RequiredLevel = @{ Value = $requiredLevel }
                MinValue = [decimal]$Column.min
                MaxValue = [decimal]$Column.max
                Precision = [int]$Column.precision
                DisplayName = $displayLabel
            }
        }
        "DateTime" {
            return @{
                "@odata.type" = "Microsoft.Dynamics.CRM.DateTimeAttributeMetadata"
                SchemaName = $Column.schemaName
                LogicalName = $Column.logicalName
                RequiredLevel = @{ Value = $requiredLevel }
                Format = "DateAndTime"
                DisplayName = $displayLabel
            }
        }
        "Boolean" {
            return @{
                "@odata.type" = "Microsoft.Dynamics.CRM.BooleanAttributeMetadata"
                SchemaName = $Column.schemaName
                LogicalName = $Column.logicalName
                RequiredLevel = @{ Value = $requiredLevel }
                OptionSet = @{
                    TrueOption = @{ Value = 1; Label = Get-LocalizedLabel -Text "Yes" }
                    FalseOption = @{ Value = 0; Label = Get-LocalizedLabel -Text "No" }
                }
                DisplayName = $displayLabel
            }
        }
        "Choice" {
            $options = @()
            foreach ($opt in $Column.options) {
                $options += @{
                    Value = [int]$opt.value
                    Label = Get-LocalizedLabel -Text $opt.label
                }
            }

            return @{
                "@odata.type" = "Microsoft.Dynamics.CRM.PicklistAttributeMetadata"
                SchemaName = $Column.schemaName
                LogicalName = $Column.logicalName
                RequiredLevel = @{ Value = $requiredLevel }
                DisplayName = $displayLabel
                OptionSet = @{ IsGlobal = $false; Options = $options }
            }
        }
        default {
            throw "Unsupported column type: $($Column.type)."
        }
    }
}

function Ensure-Table {
    param(
        $Table,
        [string]$ApiRoot,
        [hashtable]$Headers
    )

    $tableQuery = "$ApiRoot/EntityDefinitions(LogicalName='$($Table.logicalName)')?$select=MetadataId"
    try {
        $existing = Invoke-DataverseApi -Method GET -Url $tableQuery -Headers $Headers
        Write-Host "Table exists: $($Table.logicalName)"
        return $existing.MetadataId
    }
    catch {
        if ($_.Exception.Response.StatusCode.value__ -ne 404) { throw }
    }

    $primaryAttributeSchema = "$($Table.schemaName)Name"
    $createBody = @{
        SchemaName = $Table.schemaName
        LogicalName = $Table.logicalName
        DisplayName = Get-LocalizedLabel -Text $Table.displayName
        DisplayCollectionName = Get-LocalizedLabel -Text $Table.pluralName
        Description = Get-LocalizedLabel -Text $Table.description
        OwnershipType = "UserOwned"
        IsActivity = $false
        Attributes = @(
            @{
                "@odata.type" = "Microsoft.Dynamics.CRM.StringAttributeMetadata"
                SchemaName = $primaryAttributeSchema
                LogicalName = $Table.primaryName
                RequiredLevel = @{ Value = "ApplicationRequired" }
                MaxLength = 200
                DisplayName = Get-LocalizedLabel -Text $Table.displayName
            }
        )
    }

    $created = Invoke-DataverseApi -Method POST -Url "$ApiRoot/EntityDefinitions" -Headers $Headers -Body $createBody
    Write-Host "Table created: $($Table.logicalName)"
    return $created.MetadataId
}

function Ensure-Column {
    param(
        $Table,
        $Column,
        [string]$ApiRoot,
        [hashtable]$Headers
    )

    if ($Column.type -eq "Lookup") {
        return
    }

    $checkUrl = "$ApiRoot/EntityDefinitions(LogicalName='$($Table.logicalName)')/Attributes(LogicalName='$($Column.logicalName)')?$select=MetadataId"
    try {
        Invoke-DataverseApi -Method GET -Url $checkUrl -Headers $Headers | Out-Null
        Write-Host "  Column exists: $($Table.logicalName).$($Column.logicalName)"
        return
    }
    catch {
        if ($_.Exception.Response.StatusCode.value__ -ne 404) { throw }
    }

    $columnBody = New-ColumnMetadata -Column $Column
    Invoke-DataverseApi -Method POST -Url "$ApiRoot/EntityDefinitions(LogicalName='$($Table.logicalName)')/Attributes" -Headers $Headers -Body $columnBody | Out-Null
    Write-Host "  Column created: $($Table.logicalName).$($Column.logicalName)"
}

function Ensure-LookupRelationship {
    param(
        $Table,
        $Column,
        [string]$ApiRoot,
        [hashtable]$Headers
    )

    $relationshipSchemaName = "$($Table.schemaName)_$($Column.schemaName)"

    $checkUrl = "$ApiRoot/RelationshipDefinitions/Microsoft.Dynamics.CRM.OneToManyRelationshipMetadata?$select=MetadataId,SchemaName&$filter=SchemaName eq '$relationshipSchemaName'"
    $existing = Invoke-DataverseApi -Method GET -Url $checkUrl -Headers $Headers
    if ($existing.value.Count -gt 0) {
        Write-Host "  Relationship exists: $relationshipSchemaName"
        return
    }

    $requiredLevel = Get-RequiredLevelValue -IsRequired $Column.required
    $relationshipBody = @{
        "@odata.type" = "Microsoft.Dynamics.CRM.OneToManyRelationshipMetadata"
        SchemaName = $relationshipSchemaName
        ReferencedEntity = $Column.target
        ReferencingEntity = $Table.logicalName
        Lookup = @{
            "@odata.type" = "Microsoft.Dynamics.CRM.LookupAttributeMetadata"
            SchemaName = $Column.schemaName
            LogicalName = $Column.logicalName
            RequiredLevel = @{ Value = $requiredLevel }
            DisplayName = Get-LocalizedLabel -Text $Column.schemaName
        }
    }

    Invoke-DataverseApi -Method POST -Url "$ApiRoot/RelationshipDefinitions" -Headers $Headers -Body $relationshipBody | Out-Null
    Write-Host "  Relationship created: $relationshipSchemaName"
}

function Add-TableToSolution {
    param(
        $Table,
        [string]$SolutionUniqueName,
        [string]$ApiRoot,
        [hashtable]$Headers
    )

    $entity = Invoke-DataverseApi -Method GET -Url "$ApiRoot/EntityDefinitions(LogicalName='$($Table.logicalName)')?$select=MetadataId" -Headers $Headers

    $body = @{
        ComponentId = $entity.MetadataId
        ComponentType = 1
        SolutionUniqueName = $SolutionUniqueName
        AddRequiredComponents = $true
    }

    try {
        Invoke-DataverseApi -Method POST -Url "$ApiRoot/AddSolutionComponent" -Headers $Headers -Body $body | Out-Null
        Write-Host "Added table to solution: $($Table.logicalName)"
    }
    catch {
        if ($_.Exception.Response.StatusCode.value__ -eq 400) {
            Write-Host "Table already in solution: $($Table.logicalName)"
        }
        else {
            throw
        }
    }
}

function Export-SolutionZip {
    param(
        [string]$SolutionUniqueName,
        [string]$OutputFile,
        [string]$ApiRoot,
        [hashtable]$Headers
    )

    $exportBody = @{ SolutionName = $SolutionUniqueName; Managed = $false }
    $result = Invoke-DataverseApi -Method POST -Url "$ApiRoot/ExportSolution" -Headers $Headers -Body $exportBody

    $bytes = [System.Convert]::FromBase64String($result.ExportSolutionFile)
    $directory = Split-Path -Parent $OutputFile
    New-Item -ItemType Directory -Path $directory -Force | Out-Null
    [System.IO.File]::WriteAllBytes($OutputFile, $bytes)

    Write-Host "Export success: $OutputFile"
}

Assert-CommandExists -Name "pac"

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$schemaFullPath = Join-Path $scriptDir $SchemaPath
if (-not (Test-Path $schemaFullPath)) {
    throw "Schema file not found: $schemaFullPath"
}

$schema = Get-Content $schemaFullPath -Raw | ConvertFrom-Json
$outputFullPath = Join-Path $scriptDir $OutputZip
$outputFullPath = [System.IO.Path]::GetFullPath($outputFullPath)

$token = Get-PacBearerToken -Url $EnvironmentUrl
$headers = @{
    Authorization = "Bearer $token"
    Accept = "application/json"
    "OData-MaxVersion" = "4.0"
    "OData-Version" = "4.0"
}
$apiRoot = "$EnvironmentUrl/api/data/v9.2"

Write-Host "Step 1/6: Ensure publisher"
$publisherId = Ensure-Publisher -Schema $schema -ApiRoot $apiRoot -Headers $headers

Write-Host "Step 2/6: Ensure solution"
$null = Ensure-Solution -Schema $schema -ApiRoot $apiRoot -Headers $headers -PublisherId $publisherId

Write-Host "Step 3/6: Ensure tables"
foreach ($table in $schema.tables) {
    $null = Ensure-Table -Table $table -ApiRoot $apiRoot -Headers $headers
}

Write-Host "Step 4/6: Ensure columns and relationships"
foreach ($table in $schema.tables) {
    foreach ($column in $table.columns) {
        if ($column.type -eq "Lookup") {
            Ensure-LookupRelationship -Table $table -Column $column -ApiRoot $apiRoot -Headers $headers
        }
        else {
            Ensure-Column -Table $table -Column $column -ApiRoot $apiRoot -Headers $headers
        }
    }
}

Write-Host "Step 5/6: Add tables to solution"
foreach ($table in $schema.tables) {
    Add-TableToSolution -Table $table -SolutionUniqueName $schema.solution.uniqueName -ApiRoot $apiRoot -Headers $headers
}

Write-Host "Step 6/6: Export unmanaged solution"
Export-SolutionZip -SolutionUniqueName $schema.solution.uniqueName -OutputFile $outputFullPath -ApiRoot $apiRoot -Headers $headers

Write-Host "Done. Now import this file in Maker Portal > Solutions > Import:"
Write-Host $outputFullPath
