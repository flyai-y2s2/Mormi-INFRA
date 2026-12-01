resource "ncloud_objectstorage_bucket" "models" {
  bucket_name = var.model_bucket_name
}

resource "ncloud_objectstorage_bucket_acl" "models" {
  bucket_name = ncloud_objectstorage_bucket.models.bucket_name
  rule        = "private"
}

# Deploy requests, deploy status, and per-service env files for the pull-based deploy agent.
resource "ncloud_objectstorage_bucket" "deploy" {
  bucket_name = var.deploy_bucket_name
}

resource "ncloud_objectstorage_bucket_acl" "deploy" {
  bucket_name = ncloud_objectstorage_bucket.deploy.bucket_name
  rule        = "private"
}
