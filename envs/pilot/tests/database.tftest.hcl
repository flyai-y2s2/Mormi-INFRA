mock_provider "ncloud" {}

variables {
  vpc_cidr                = "10.42.0.0/16"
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

run "places_single_postgresql_in_private_db_subnet" {
  command = plan

  # Supply distinct provider-assigned IDs so plan can verify the references.
  override_resource {
    target          = ncloud_subnet.pilot["db"]
    override_during = plan
    values          = { id = "103" }
  }

  assert {
    condition = (
      ncloud_postgresql.pilot.subnet_no == ncloud_subnet.pilot["db"].id &&
      ncloud_postgresql.pilot.client_cidr == "10.42.2.0/24" &&
      ncloud_postgresql.pilot.ha == false &&
      ncloud_postgresql.pilot.storage_encryption == false
    )
    error_message = "The Rocky-based pilot must use a single DB server with storage encryption disabled and access limited to the app subnet."
  }

  assert {
    condition = (
      ncloud_postgresql.pilot.backup == true &&
      ncloud_postgresql.pilot.backup_file_retention_period == 7 &&
      ncloud_postgresql.pilot.automatic_backup == false &&
      ncloud_postgresql.pilot.backup_time == "03:00"
    )
    error_message = "PostgreSQL must keep daily backups for 7 days starting at 03:00 by default."
  }
}

run "gives_each_service_its_own_user_and_database" {
  command = plan

  assert {
    condition = toset([
      for user in ncloud_postgresql_users.app.postgresql_user_list :
      "${user.name} ${user.client_cidr} ${user.replication_role}"
    ]) == toset(["mormi_be 10.42.2.0/24 false", "mormi_ai 10.42.2.0/24 false"])
    error_message = "BE and AI must each get a non-replication user limited to the app subnet."
  }

  assert {
    condition = toset([
      for db in ncloud_postgresql_databases.app.postgresql_database_list : "${db.name} ${db.owner}"
    ]) == toset(["mormi_be mormi_be", "mormi_ai mormi_ai"])
    error_message = "Each service database must be owned by that service's user."
  }
}

run "allows_postgresql_only_from_app_vm_acgs" {
  command = plan

  override_resource {
    target          = ncloud_access_control_group.web
    override_during = plan
    values          = { id = "401" }
  }

  override_resource {
    target          = ncloud_access_control_group.ai
    override_during = plan
    values          = { id = "402" }
  }

  override_resource {
    target          = ncloud_postgresql.pilot
    override_during = plan
    values = {
      id                           = "701"
      access_control_group_no_list = ["702"]
    }
  }

  assert {
    condition = (
      ncloud_access_control_group_rule.db.access_control_group_no == "702" &&
      toset([
        for rule in ncloud_access_control_group_rule.db.inbound :
        "${rule.protocol} ${coalesce(rule.ip_block, rule.source_access_control_group_no)} ${rule.port_range}"
      ]) == toset(["TCP 401 5432", "TCP 402 5432"])
    )
    error_message = "The Cloud DB ACG must accept 5432 only from the Web/WAS and AI ACGs."
  }
}

run "rejects_non_16_engine" {
  command = plan

  variables {
    db_engine_version_code = "17.11"
  }

  expect_failures = [var.db_engine_version_code]
}
