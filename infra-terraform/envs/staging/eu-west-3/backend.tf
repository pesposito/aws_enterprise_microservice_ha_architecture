terraform {
  backend "s3" {
    bucket         = "mshop-tfstate-eu-west-3-REPLACE_ACCOUNT_ID"
    key            = "staging/eu-west-3/terraform.tfstate"
    region         = "eu-west-3"
    dynamodb_table = "mshop-tflock"
    encrypt        = true
    kms_key_id     = "alias/mshop-tfstate"
  }
}
