locals {
  # AWS managed policies for container registry access
  ecr_policy_arns = {
    none                  = ""
    readonly              = "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryReadOnly"
    readonly-pullthrough  = "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryReadOnly"
    poweruser             = "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryPowerUser"
    poweruser-pullthrough = "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryPowerUser"
    full                  = "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryFullAccess"
  }

  # VPC, subnet, and security group creation flags
  create_vpc            = var.create_vpc != null ? var.create_vpc : var.vpc_id == ""
  create_security_group = length(var.security_group_ids) == 0
  use_custom_azs        = var.availability_zones != ""

  # Secrets and artifacts bucket settings
  create_secrets_bucket = var.enable_secrets_plugin && var.secrets_bucket == ""
  secrets_bucket_sse    = local.create_secrets_bucket && var.secrets_bucket_encryption
  use_existing_secrets  = var.secrets_bucket != ""
  has_secrets_bucket    = local.create_secrets_bucket || local.use_existing_secrets
  use_artifacts_bucket  = var.artifacts_bucket != ""

  # The AMI only seeds git mirrors on Linux, and only when mirrors are enabled.
  has_git_mirror_seed_bucket = !local.is_windows && var.buildkite_agent_enable_git_mirrors && var.git_mirror_seed_bucket != ""
  git_mirror_seeds_prefix    = "git-mirror-seeds"

  # Instance role, permissions boundary, and policy settings
  use_custom_iam_role              = var.instance_role_arn != ""
  use_custom_role_name             = var.instance_role_name != ""
  use_custom_instance_profile_name = var.instance_profile_name != ""
  use_permissions_boundary         = var.instance_role_permissions_boundary_arn != ""

  custom_role_name = local.use_custom_iam_role ? element(split("/", var.instance_role_arn), length(split("/", var.instance_role_arn)) - 1) : ""

  use_custom_scaler_lambda_role         = var.scaler_lambda_role_arn != ""
  use_custom_asg_process_suspender_role = var.asg_process_suspender_role_arn != ""
  use_custom_stop_buildkite_agents_role = var.stop_buildkite_agents_role_arn != ""

  # Parse comma-separated role tags into list
  role_tag_list  = compact(split(",", var.instance_role_tags))
  role_tag_count = length(local.role_tag_list)

  # managed_policy_arns entries stay keyed by ARN so existing attachments keep
  # their state addresses. managed_policies entries are keyed by the caller's
  # static names, so their ARNs can be unknown until apply.
  instance_managed_policies = merge(
    { for arn in toset(var.managed_policy_arns) : arn => arn },
    var.managed_policies,
  )

  # Image ID selection and parameter store settings
  use_custom_ami    = var.image_id != ""
  use_ami_parameter = var.image_id_parameter != ""

  # Region-specific AMI IDs by distribution and architecture
  # AMI mappings for Buildkite Agent - these are the latest built AMIs from elastic-ci-stack-for-aws
  # See https://github.com/buildkite/elastic-ci-stack-for-aws for source
  buildkite_ami_mapping = {
    us-east-1                    = { linuxamd64 = "ami-04dc53eccf753cbfc", linuxarm64 = "ami-026b366743da0937f", windows = "ami-035e84d8c58303c90", ubuntu2404amd64 = "ami-0cf7ee3ca685aede1", ubuntu2404arm64 = "ami-06999916a6f310408", windows2025 = "ami-0513f4ad82834956e" }
    us-east-2                    = { linuxamd64 = "ami-0cea240e4174478fd", linuxarm64 = "ami-0f1500fe2ae63c3a4", windows = "ami-09b219a4334119d84", ubuntu2404amd64 = "ami-06917680fb675bd24", ubuntu2404arm64 = "ami-04385e03549eb8a93", windows2025 = "ami-0df05d34c52ce6887" }
    us-west-1                    = { linuxamd64 = "ami-0da8c4330e838ae75", linuxarm64 = "ami-05acc89b2fb1b8ef1", windows = "ami-0b43395456350f8d0", ubuntu2404amd64 = "ami-0b93c44029803682f", ubuntu2404arm64 = "ami-0112b601706729d9f", windows2025 = "ami-0f778e6c5e2aaf400" }
    us-west-2                    = { linuxamd64 = "ami-04e24960279ea71e9", linuxarm64 = "ami-09f3e9bc94de6fef0", windows = "ami-0fd1bf6361259e149", ubuntu2404amd64 = "ami-0fb4a66f71cba391f", ubuntu2404arm64 = "ami-01279b045c2bc8f29", windows2025 = "ami-08e4478e87bf86dd3" }
    af-south-1                   = { linuxamd64 = "ami-08b641640bbbf9948", linuxarm64 = "ami-0eb98e79d330b3322", windows = "ami-04c34badaf30172e2", ubuntu2404amd64 = "ami-02ff8df9a9ad72e4c", ubuntu2404arm64 = "ami-0d017d442bd8cbaa7", windows2025 = "ami-0bf779f365c022f67" }
    ap-east-1                    = { linuxamd64 = "ami-0ef8aa5ff1a302c59", linuxarm64 = "ami-0da49d52cf10e489b", windows = "ami-0533e4da858e54b79", ubuntu2404amd64 = "ami-0d67e93d3a311b7f9", ubuntu2404arm64 = "ami-027843f2b80e53762", windows2025 = "ami-011913c58b50b1c7b" }
    ap-south-1                   = { linuxamd64 = "ami-02398853e0e9e1c1a", linuxarm64 = "ami-07d72c91891ca0fa0", windows = "ami-0011bc50f92a1fd02", ubuntu2404amd64 = "ami-01779272b0a837219", ubuntu2404arm64 = "ami-0af9577a0eec048f8", windows2025 = "ami-004375f315672f9c7" }
    ap-northeast-2               = { linuxamd64 = "ami-0995d8e4a49af2d44", linuxarm64 = "ami-0eec549b411758f51", windows = "ami-02825e91c2990a709", ubuntu2404amd64 = "ami-0c045e96187630df5", ubuntu2404arm64 = "ami-031ea14a241c3f27b", windows2025 = "ami-0ded52b35ffba4053" }
    ap-northeast-1               = { linuxamd64 = "ami-02b5c16a6078de14c", linuxarm64 = "ami-09e6b97badea0752b", windows = "ami-04a85d8f54eed43b2", ubuntu2404amd64 = "ami-032cd519ad96b34a9", ubuntu2404arm64 = "ami-0d723b9f5b6a3ddfe", windows2025 = "ami-002b1a236a431f5ff" }
    ap-southeast-2               = { linuxamd64 = "ami-09002fcb2f73aafbd", linuxarm64 = "ami-077d595a02166a34e", windows = "ami-087a7d549ed0d8c17", ubuntu2404amd64 = "ami-00847d98532ec9932", ubuntu2404arm64 = "ami-06bb1cd0bb73c9713", windows2025 = "ami-00a26a4d052f443a9" }
    ap-southeast-1               = { linuxamd64 = "ami-0efc0f57aa663fa25", linuxarm64 = "ami-0428ae17fa22f9537", windows = "ami-03e3336c76e20a130", ubuntu2404amd64 = "ami-002e0942a7778bc7c", ubuntu2404arm64 = "ami-0dfc8c228427289bd", windows2025 = "ami-05301f1b12af6111a" }
    ca-central-1                 = { linuxamd64 = "ami-07d5917cd463754e0", linuxarm64 = "ami-01b0dcff5b53fee8f", windows = "ami-0ee6c2035878e29d5", ubuntu2404amd64 = "ami-095508c5c3cac8003", ubuntu2404arm64 = "ami-0cfaa4bead9b0a32f", windows2025 = "ami-066c524b784a603d9" }
    eu-central-1                 = { linuxamd64 = "ami-036ab72468500d0be", linuxarm64 = "ami-045a387985ce99527", windows = "ami-0ce661e2b4afe59a3", ubuntu2404amd64 = "ami-0eafc118298346cd5", ubuntu2404arm64 = "ami-0617c8a12281e3758", windows2025 = "ami-0e859fe703d514663" }
    eu-west-1                    = { linuxamd64 = "ami-0c969a4c64f950f42", linuxarm64 = "ami-06bedac635d839a35", windows = "ami-08ce6962e0576e1cf", ubuntu2404amd64 = "ami-0688095cf095da97b", ubuntu2404arm64 = "ami-0c7626d7609e3b97f", windows2025 = "ami-04112e5aaa03fdf10" }
    eu-west-2                    = { linuxamd64 = "ami-05f03dd40a3ca54a7", linuxarm64 = "ami-0fb54d3ec73290dbb", windows = "ami-067dbf684db0ebcc2", ubuntu2404amd64 = "ami-086ae7f31c414444c", ubuntu2404arm64 = "ami-0ba9415a64e5a62e1", windows2025 = "ami-0e6f1a3c8a57d07e6" }
    eu-south-1                   = { linuxamd64 = "ami-04b149b408593cfe2", linuxarm64 = "ami-0a933bd423f12c67e", windows = "ami-0a2d0eb6db0808ef9", ubuntu2404amd64 = "ami-0bb49ee3401132337", ubuntu2404arm64 = "ami-06f1ebb57bc72d602", windows2025 = "ami-0c9280ff8d5aad6e5" }
    eu-west-3                    = { linuxamd64 = "ami-06f4a61f10e65daa8", linuxarm64 = "ami-016c3f736a04b3a35", windows = "ami-04194ba586d7a0b6e", ubuntu2404amd64 = "ami-03db3653e8c2a2356", ubuntu2404arm64 = "ami-0ff087686ba7ae218", windows2025 = "ami-00f7ae1a80ce2271c" }
    eu-north-1                   = { linuxamd64 = "ami-0d53d211da37bc107", linuxarm64 = "ami-0941a88d091e79238", windows = "ami-073e8b9414cd5d332", ubuntu2404amd64 = "ami-04466cf124f3ae687", ubuntu2404arm64 = "ami-0696a5d29f6965443", windows2025 = "ami-08fd1af33b74214f3" }
    sa-east-1                    = { linuxamd64 = "ami-07921152e62f19db4", linuxarm64 = "ami-0d739c881ebf06182", windows = "ami-0591c7957ed8a31d8", ubuntu2404amd64 = "ami-0210c5d7804510301", ubuntu2404arm64 = "ami-071a2a6371b3edd3a", windows2025 = "ami-05559a2d8f016212e" }
    cloudformation_stack_version = "v7.21.0"
  }

  # Region-specific Lambda deployment bucket
  # us-east-1 uses "buildkite-lambdas", all other regions append the region suffix
  agent_scaler_s3_bucket         = data.aws_region.current.region == "us-east-1" ? "buildkite-lambdas" : "buildkite-lambdas-${data.aws_region.current.region}"
  buildkite_agent_scaler_version = "1.16.1"
  # Created and updated by the scaler itself, as in the upstream scaler template
  scaler_last_scale_in_parameter = "/buildkite-agent-scaler/${local.stack_name_full}/last-scale-in"
  # Detect ARM and burstable instances from instance type family
  instance_type_family = split(".", split(",", var.instance_types)[0])[0]

  # ARM (AWS Graviton) families carry a "g" in the options position, right after
  # the generation digit (e.g. c8gd, m8gn, r8gb, x8g, i8g, hpc7g, g5g, x2gd). a1
  # is the original Graviton1 family and predates this convention, so it has no "g".
  # https://docs.aws.amazon.com/ec2/latest/instancetypes/instance-type-names.html
  is_arm_instance = (
    local.instance_type_family == "a1" ||
    can(regex("^[a-z]+[0-9]+g", local.instance_type_family))
  )

  # Burstable (T series) instances earn and spend CPU credits. The "t" series
  # letter in the first position identifies them (t2, t3, t3a, t4g).
  # https://docs.aws.amazon.com/ec2/latest/instancetypes/instance-type-names.html
  is_burstable_instance = can(regex("^t[0-9]", local.instance_type_family))

  is_windows = var.instance_operating_system == "windows"
  is_ubuntu  = !local.is_windows && var.linux_distribution == "ubuntu2404"
  ami_architecture = local.is_windows ? (var.windows_server_version == "2025" ? "windows2025" : "windows") : (
    local.is_ubuntu ? (local.is_arm_instance ? "ubuntu2404arm64" : "ubuntu2404amd64") : (local.is_arm_instance ? "linuxarm64" : "linuxamd64")
  )
  selected_ami_id = local.buildkite_ami_mapping[data.aws_region.current.region][local.ami_architecture]

  # Instance naming and timeout settings
  use_default_timeout      = var.instance_creation_timeout == ""
  use_custom_name          = var.instance_name != ""
  has_variable_size        = var.max_size != var.min_size
  enable_scheduled_scaling = var.enable_scheduled_scaling

  # EBS volume type detection and device naming
  use_default_volume_name = var.root_volume_name == ""
  is_gp3_volume           = var.root_volume_type == "gp3"
  supports_iops           = contains(["io1", "io2", "gp3"], var.root_volume_type)

  # Container registry access settings
  enable_ecr             = var.ecr_access_policy != "none"
  enable_ecr_pullthrough = contains(["readonly-pullthrough", "poweruser-pullthrough"], var.ecr_access_policy)
  ecr_pullthrough_repository_arns = [
    for prefix in distinct(var.ecr_pullthrough_repository_prefixes) :
    "arn:${data.aws_partition.current.partition}:ecr:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:repository/${prefix}/*"
  ]

  # Buildkite agent token and parameter store settings
  use_custom_token_path    = var.buildkite_agent_token_parameter_store_path != ""
  token_path_is_arn        = startswith(var.buildkite_agent_token_parameter_store_path, "arn:")
  use_custom_token_kms     = var.buildkite_agent_token_parameter_store_kms_key != ""
  token_kms_key_is_arn     = startswith(var.buildkite_agent_token_parameter_store_kms_key, "arn:")
  create_token_parameter   = var.buildkite_agent_token_parameter_store_path == ""
  enable_graceful_shutdown = var.buildkite_agent_enable_graceful_shutdown

  # KMS key settings for pipeline signature verification
  use_existing_signing_key = var.pipeline_signing_kms_key_id != ""
  create_signing_key       = var.pipeline_signing_kms_key_id == "" && var.pipeline_signing_kms_key_spec != "none"
  has_signing_key          = local.create_signing_key || local.use_existing_signing_key
  signing_key_full_access  = var.pipeline_signing_kms_access == "sign-and-verify"
  signing_key_is_arn       = startswith(var.pipeline_signing_kms_key_id, "arn:")

  # Computed signing key ARN (for use in templates)
  signing_key_arn = local.create_signing_key ? "arn:aws:kms:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:key/${aws_kms_key.pipeline_signing_kms_key[0].key_id}" : var.pipeline_signing_kms_key_id

  # Computed agent token parameter ARN (for IAM policies)
  # A parameter shared from another account is referenced by its full ARN.
  agent_token_parameter_arn = local.token_path_is_arn ? var.buildkite_agent_token_parameter_store_path : (
    local.use_custom_token_path ? "arn:aws:ssm:*:*:parameter${var.buildkite_agent_token_parameter_store_path}" : "arn:aws:ssm:*:*:parameter/buildkite/elastic-ci-stack/${local.stack_name_full}/agent-token"
  )

  # Computed agent token KMS key ARN (for IAM policies). A key in another account must be given as an ARN.
  agent_token_kms_key_arn = local.token_kms_key_is_arn ? var.buildkite_agent_token_parameter_store_kms_key : "arn:aws:kms:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:key/${var.buildkite_agent_token_parameter_store_kms_key}"

  # Determine AMI ID from custom, parameter, or Buildkite mapping
  computed_ami_id = local.use_custom_ami ? var.image_id : (local.use_ami_parameter ? data.aws_ssm_parameter.ami[0].value : local.selected_ami_id)

  # Windows and Ubuntu AMIs root on /dev/sda1; Amazon Linux roots on /dev/xvda.
  root_device_name = local.use_default_volume_name ? (local.is_windows || local.is_ubuntu ? "/dev/sda1" : "/dev/xvda") : var.root_volume_name

  # SSH key and authorized users settings
  use_ssh_key        = var.key_name != ""
  enable_ssh_ingress = local.create_security_group && (local.use_ssh_key || var.authorized_users_url != "")

  # Cost allocation tag settings
  enable_cost_tags = var.enable_cost_allocation_tags

  # Stack naming and tagging
  stack_name_full = "${var.stack_name}-${random_id.stack_suffix.hex}"

  # aws_iam_role.name_prefix must be <= 38 chars because the AWS provider appends
  # a generated suffix and IAM role names must be <= 64 chars.
  stop_buildkite_agents_role_name_prefix = substr("${local.stack_name_full}-stop-bk-", 0, 38)

  common_tags = merge(
    var.tags,
    local.enable_cost_tags ? {
      (var.cost_allocation_tag_name) = var.cost_allocation_tag_value
    } : {},
    {
      ManagedBy = "Terraform"
      Stack     = local.stack_name_full
    }
  )
}
