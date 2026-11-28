output "vpc_id" {
  description = "ID of the Mormi pilot VPC."
  value       = ncloud_vpc.mormi.id
}

output "db_private_domain" {
  description = "Private domain the app VMs use to reach PostgreSQL."
  value       = one(ncloud_postgresql.pilot.postgresql_server_list[*].private_domain)
}

output "model_bucket_name" {
  description = "Private bucket that stores Ladder model files."
  value       = ncloud_objectstorage_bucket.models.bucket_name
}
