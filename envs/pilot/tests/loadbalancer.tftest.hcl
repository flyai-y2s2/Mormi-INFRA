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

run "puts_public_alb_in_lb_subnet_in_front_of_web_vm" {
  command = plan

  # Supply distinct provider-assigned IDs so plan can verify the references.
  override_resource {
    target          = ncloud_subnet.pilot["lb"]
    override_during = plan
    values          = { id = "100" }
  }

  override_resource {
    target          = ncloud_server.web
    override_during = plan
    values          = { id = "801" }
  }

  override_resource {
    target          = ncloud_lb_target_group.web
    override_during = plan
    values          = { id = "802" }
  }

  assert {
    condition = (
      ncloud_lb.web.type == "APPLICATION" &&
      ncloud_lb.web.network_type == "PUBLIC" &&
      ncloud_lb.web.subnet_no_list == tolist([ncloud_subnet.pilot["lb"].id]) &&
      ncloud_lb.web.idle_timeout > 60
    )
    error_message = "The ALB must be public, sit in the LB subnet, and outlast the 60s browser timeout."
  }

  assert {
    condition = (
      ncloud_lb_target_group.web.protocol == "HTTP" &&
      ncloud_lb_target_group.web.port == 80 &&
      one(ncloud_lb_target_group.web.health_check).port == 80 &&
      one(ncloud_lb_target_group.web.health_check).url_path == "/api/be/health" &&
      ncloud_lb_target_group_attachment.web.target_group_no == ncloud_lb_target_group.web.id &&
      ncloud_lb_target_group_attachment.web.target_no_list == tolist([ncloud_server.web.id])
    )
    error_message = "The target group must send HTTP to the Web/WAS VM on the Nginx port and check the BE path."
  }

  assert {
    condition = (
      ncloud_lb_listener.https.port == 443 &&
      ncloud_lb_listener.https.protocol == "HTTPS" &&
      ncloud_lb_listener.https.ssl_certificate_no == "72761" &&
      ncloud_lb_listener.https.tls_min_version_type == "TLSV12" &&
      ncloud_lb_listener.https.target_group_no == ncloud_lb_target_group.web.id &&
      ncloud_lb_listener.http.port == 80 &&
      ncloud_lb_listener.http.protocol == "HTTP"
    )
    error_message = "The ALB must terminate TLS 1.2+ on 443 with the site certificate and also accept HTTP on 80."
  }
}

run "rejects_certificate_name_instead_of_number" {
  command = plan

  variables {
    ssl_certificate_no = "mormi-pilot-web"
  }

  expect_failures = [var.ssl_certificate_no]
}
