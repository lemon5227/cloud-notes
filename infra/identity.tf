# Least privilege for the pipeline: the GitHub Actions identity (created once
# by hand, see README "One-time prerequisites") may manage VMs - which
# includes Run command - but only inside this resource group.
resource "azurerm_role_assignment" "deployer" {
  count                = var.deployer_object_id == "" ? 0 : 1
  scope                = azurerm_resource_group.main.id
  role_definition_name = "Virtual Machine Contributor"
  principal_id         = var.deployer_object_id
  principal_type       = "ServicePrincipal"
}
