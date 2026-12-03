# Copy to config.local.ps1 (gitignored) and fill in your own values.
# Find them with:  az account list --all -o table
$TenantA = "00000000-0000-0000-0000-000000000000"   # tenant A
$SubA    = "00000000-0000-0000-0000-000000000000"   # tenant A: primary SQL + AzCopy source
$SubB    = "00000000-0000-0000-0000-000000000000"   # tenant A: cross-subscription target
$TenantB = "00000000-0000-0000-0000-000000000000"   # tenant B
$SubC    = "00000000-0000-0000-0000-000000000000"   # tenant B: cross-tenant target
$Suffix  = "demo01"                                 # 3-8 lowercase letters/digits, globally unique-ish
# $Location = "swedencentral"                       # any region that accepts new SQL servers
