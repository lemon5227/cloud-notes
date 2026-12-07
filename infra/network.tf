# Virtual network and subnet: the private network the VM's NIC is attached to.
resource "azurerm_virtual_network" "main" {
  name                = "cloud-notes-vnet"
  address_space       = [var.vnet_cidr]
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  tags                = local.tags
}

resource "azurerm_subnet" "app" {
  name                 = "app-subnet"
  resource_group_name  = azurerm_resource_group.main.name
  virtual_network_name = azurerm_virtual_network.main.name
  address_prefixes     = [var.subnet_cidr]
}

# Network security group = the firewall in front of the subnet.
# The only inbound rule opens HTTP. There is NO rule for 22 (SSH) or 5432
# (PostgreSQL): Azure's built-in DenyAllInBound rule (priority 65500) drops
# them. Deployments use Run command through the Azure API instead of SSH.
resource "azurerm_network_security_group" "app" {
  name                = "cloud-notes-nsg"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  tags                = local.tags

  security_rule {
    name                       = "Allow-HTTP"
    priority                   = 100
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "80"
    source_address_prefix      = var.http_source
    destination_address_prefix = "*"
  }
}

resource "azurerm_subnet_network_security_group_association" "app" {
  subnet_id                 = azurerm_subnet.app.id
  network_security_group_id = azurerm_network_security_group.app.id
}

# Static public IP with a DNS name: the address of the web application.
# Static = it stays the same when the VM is stopped and started.
resource "azurerm_public_ip" "app" {
  name                = "cloud-notes-ip"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  allocation_method   = "Static"
  sku                 = "Standard"
  domain_name_label   = "cloud-notes-${random_string.suffix.result}"
  tags                = local.tags
}

# The VM's network card: private IP in the subnet + the public IP.
resource "azurerm_network_interface" "app" {
  name                = "cloud-notes-nic"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  tags                = local.tags

  ip_configuration {
    name                          = "internal"
    subnet_id                     = azurerm_subnet.app.id
    private_ip_address_allocation = "Dynamic"
    public_ip_address_id          = azurerm_public_ip.app.id
  }
}
