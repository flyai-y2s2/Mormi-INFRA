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

run "keeps_model_bucket_private" {
  command = plan

  assert {
    condition = (
      ncloud_objectstorage_bucket.models.bucket_name == "mormi-pilot-models" &&
      ncloud_objectstorage_bucket_acl.models.bucket_name == ncloud_objectstorage_bucket.models.bucket_name &&
      ncloud_objectstorage_bucket_acl.models.rule == "private"
    )
    error_message = "The model bucket must exist with a private ACL."
  }

  assert {
    condition = (
      ncloud_objectstorage_bucket.deploy.bucket_name == "mormi-pilot-deploy" &&
      ncloud_objectstorage_bucket_acl.deploy.bucket_name == ncloud_objectstorage_bucket.deploy.bucket_name &&
      ncloud_objectstorage_bucket_acl.deploy.rule == "private"
    )
    error_message = "The deploy bucket holds env files, so it must have a private ACL."
  }
}

run "rejects_invalid_bucket_name" {
  command = plan

  variables {
    model_bucket_name = "Mormi_Models"
  }

  expect_failures = [var.model_bucket_name]
}
