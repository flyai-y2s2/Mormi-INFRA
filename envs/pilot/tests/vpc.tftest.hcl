mock_provider "ncloud" {}

variables {
  zone                    = "KR-1"
  server_image_number     = "12345678"
  web_server_spec_code    = "c2-g3"
  ai_server_spec_code     = "c2-g3"
  db_image_product_code   = "SW.VPGSL.OS.LNX64.ROCKY.08.PGSQL.B050.G003"
  db_product_code         = "SVR.VPGSL.DBSVR.AMD.HICPU.C002.M004.NET.SSD.B050.G003"
  db_engine_version_code  = "16.14"
  ssl_certificate_no      = "72761"
  deploy_agent_access_key = "testaccesskey"
  deploy_agent_secret_key = "testsecretkey"
}

run "plans_pilot_network" {
  command = plan
  variables {
    vpc_cidr = "10.42.0.0/16"
  }

  assert {
    condition     = ncloud_vpc.mormi.ipv4_cidr_block == var.vpc_cidr
    error_message = "The planned VPC must use the CIDR supplied by the caller."
  }

  assert {
    condition = {
      for role, subnet in ncloud_subnet.pilot : role => {
        cidr  = subnet.subnet
        type  = subnet.subnet_type
        usage = subnet.usage_type
        zone  = subnet.zone
      }
      } == {
      lb         = { cidr = "10.42.0.0/24", type = "PUBLIC", usage = "LOADB", zone = "KR-1" }
      nat        = { cidr = "10.42.1.0/24", type = "PUBLIC", usage = "NATGW", zone = "KR-1" }
      app        = { cidr = "10.42.2.0/24", type = "PRIVATE", usage = "GEN", zone = "KR-1" }
      db         = { cidr = "10.42.3.0/24", type = "PRIVATE", usage = "GEN", zone = "KR-1" }
      management = { cidr = "10.42.4.0/24", type = "PUBLIC", usage = "GEN", zone = "KR-1" }
    }
    error_message = "The planned subnet CIDRs, types, usages, and zone must match the pilot network design."
  }
}

run "rejects_non_network_address" {
  command = plan

  variables {
    vpc_cidr = "10.42.1.0/16"
  }

  expect_failures = [var.vpc_cidr]
}
