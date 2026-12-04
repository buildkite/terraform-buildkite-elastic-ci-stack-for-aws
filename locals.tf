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
    us-east-1                    = { linuxamd64 = "ami-008ca6d2267a75a20", linuxarm64 = "ami-0665e4e210238a1e7", windows = "ami-02174eda463317bd6", ubuntu2404amd64 = "ami-0ab0fc8672355d87c", ubuntu2404arm64 = "ami-0036cd53f0be0d152", windows2025 = "ami-09f90885b6be840e6" }
    us-east-2                    = { linuxamd64 = "ami-0f5b12440f27d5a72", linuxarm64 = "ami-05e665f351f5efc09", windows = "ami-07e36b1bfe44ebe58", ubuntu2404amd64 = "ami-09f723f0e262b08b9", ubuntu2404arm64 = "ami-0e9e1baec83ccbdcd", windows2025 = "ami-017fbe99c96ce1ee4" }
    us-west-1                    = { linuxamd64 = "ami-0a427b70a374fac5d", linuxarm64 = "ami-07d3362835ee9ac4c", windows = "ami-0970f5d201a6af04d", ubuntu2404amd64 = "ami-0579546111e4d2c08", ubuntu2404arm64 = "ami-01bc2bf547ee6297e", windows2025 = "ami-0663cf63728ea202c" }
    us-west-2                    = { linuxamd64 = "ami-01d40feaf17439734", linuxarm64 = "ami-0d56cfd9dda869426", windows = "ami-0934d5b24f459b606", ubuntu2404amd64 = "ami-0dcaf190adf5cbef6", ubuntu2404arm64 = "ami-0d98bf188ecfe4d40", windows2025 = "ami-0a825c6c23f7e7083" }
    af-south-1                   = { linuxamd64 = "ami-0ec40ba235b8c6ac9", linuxarm64 = "ami-0705aa3e2cad723e7", windows = "ami-0be5d6991af328734", ubuntu2404amd64 = "ami-060bc16cfac178e79", ubuntu2404arm64 = "ami-0f509e2ba06b1dfe7", windows2025 = "ami-048e0a95746313a78" }
    ap-east-1                    = { linuxamd64 = "ami-0d720321a34386e6a", linuxarm64 = "ami-02782d32dfc6e8793", windows = "ami-0d77b2b4f711fa3f2", ubuntu2404amd64 = "ami-0ccb88670c4d35e42", ubuntu2404arm64 = "ami-0091c345ce0de4607", windows2025 = "ami-057a4225c1d84792c" }
    ap-south-1                   = { linuxamd64 = "ami-0c936e674f2a034ab", linuxarm64 = "ami-0bc854fc7b308fabb", windows = "ami-084a93beea4688a74", ubuntu2404amd64 = "ami-0142cac3381a6a284", ubuntu2404arm64 = "ami-0427645d55996eee4", windows2025 = "ami-0a5ba63cfcd5b418c" }
    ap-northeast-2               = { linuxamd64 = "ami-0cf88aa03377a1b51", linuxarm64 = "ami-0b1ec667bada22629", windows = "ami-090493cbf00375f4b", ubuntu2404amd64 = "ami-0fe5da1b054ecf9d2", ubuntu2404arm64 = "ami-0fd28f86e45a3d323", windows2025 = "ami-0d40117b4835ae218" }
    ap-northeast-1               = { linuxamd64 = "ami-0ae07a9b9b2e1b93d", linuxarm64 = "ami-090fb0bc86d097833", windows = "ami-00f3804512928c3e8", ubuntu2404amd64 = "ami-0f8d750a920fe3ad5", ubuntu2404arm64 = "ami-0aa06be359ffa0e28", windows2025 = "ami-08c4dce611390aeee" }
    ap-southeast-2               = { linuxamd64 = "ami-016826599d6a86640", linuxarm64 = "ami-08210dbf101b77057", windows = "ami-0c3ca28bababbaa7a", ubuntu2404amd64 = "ami-04060d9b01be7ab67", ubuntu2404arm64 = "ami-0266da015d4aff1b3", windows2025 = "ami-088385155f51a325c" }
    ap-southeast-1               = { linuxamd64 = "ami-074af48d9e783c6a8", linuxarm64 = "ami-0fd97eeaa6c31aba0", windows = "ami-0d7affd3d5a15e5fc", ubuntu2404amd64 = "ami-0610f6660be4036ab", ubuntu2404arm64 = "ami-0fe5d43e373202422", windows2025 = "ami-06595799eae3b8535" }
    ca-central-1                 = { linuxamd64 = "ami-02dac0ed206d13267", linuxarm64 = "ami-007a4a8b837d75514", windows = "ami-050c3d1d249008b2c", ubuntu2404amd64 = "ami-06ccf2f11b0e7bcc2", ubuntu2404arm64 = "ami-0b74dcf34ac16d922", windows2025 = "ami-033b482cc4deefbe9" }
    eu-central-1                 = { linuxamd64 = "ami-0e72f650aec0635e3", linuxarm64 = "ami-07d7c807ac0dbfb6a", windows = "ami-0fea3c6eebcd3bf8d", ubuntu2404amd64 = "ami-017fd9c32e5778aeb", ubuntu2404arm64 = "ami-06192f6f6b139969b", windows2025 = "ami-0b1ec5cf3fffea1bb" }
    eu-west-1                    = { linuxamd64 = "ami-0d8790f12f0f42306", linuxarm64 = "ami-0b3cc26065d173265", windows = "ami-0de2eac3813f426f9", ubuntu2404amd64 = "ami-0fa011c64646df8c1", ubuntu2404arm64 = "ami-0e8cd7b109d26b36b", windows2025 = "ami-053f8479aabb3e407" }
    eu-west-2                    = { linuxamd64 = "ami-00d143febcb7f0506", linuxarm64 = "ami-0b8b4273becaecd21", windows = "ami-0a0de66d4570bd981", ubuntu2404amd64 = "ami-0330c6b98b1fbc88f", ubuntu2404arm64 = "ami-0b9f0bbaf7551c6e2", windows2025 = "ami-0ba3d0e30a9b3f5dc" }
    eu-south-1                   = { linuxamd64 = "ami-014bc80faeceb0b21", linuxarm64 = "ami-09995db3f42d15653", windows = "ami-004743b0af7210f06", ubuntu2404amd64 = "ami-0aadb81e6e5f5fa51", ubuntu2404arm64 = "ami-009050b522f655cf9", windows2025 = "ami-09e6f36ecc59cf4f5" }
    eu-west-3                    = { linuxamd64 = "ami-0c604fb715bf5ab2d", linuxarm64 = "ami-045e63dc13a15133c", windows = "ami-0ccc73513354636e8", ubuntu2404amd64 = "ami-09c4b4da8192ff3f0", ubuntu2404arm64 = "ami-0820ad460e83e7c5d", windows2025 = "ami-0a16088743d53ac18" }
    eu-north-1                   = { linuxamd64 = "ami-076193b597acacd3b", linuxarm64 = "ami-0afbcbc7b1e52dcb0", windows = "ami-0855e945938328d4b", ubuntu2404amd64 = "ami-098f2ae2c01ebd4da", ubuntu2404arm64 = "ami-078734361df12f883", windows2025 = "ami-000742e66e355adda" }
    sa-east-1                    = { linuxamd64 = "ami-00cb324ba59547b1c", linuxarm64 = "ami-017d14c6a80ca684e", windows = "ami-0539648e81dd7eb67", ubuntu2404amd64 = "ami-0756ea4a1b939c507", ubuntu2404arm64 = "ami-0eee89106e4691fff", windows2025 = "ami-0e5b92349b4dd3204" }
    cloudformation_stack_version = "v7.17.0"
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
