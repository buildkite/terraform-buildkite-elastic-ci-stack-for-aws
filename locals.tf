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
    us-east-1                    = { linuxamd64 = "ami-08aea7cb47a43fc72", linuxarm64 = "ami-01534885007c940db", windows = "ami-083e1edaca9f1c1eb", ubuntu2404amd64 = "ami-01bbad81c99506e27", ubuntu2404arm64 = "ami-0726e00075df6b911", windows2025 = "ami-0baa5f706c2590732" }
    us-east-2                    = { linuxamd64 = "ami-0431185cd807a6601", linuxarm64 = "ami-082722b441855d3d6", windows = "ami-01d77150e9042eec5", ubuntu2404amd64 = "ami-00b415f9f3b74127f", ubuntu2404arm64 = "ami-04946bd3119fb531a", windows2025 = "ami-06bbe13f775e7d87b" }
    us-west-1                    = { linuxamd64 = "ami-057816d668524293c", linuxarm64 = "ami-0d609d3a57ec614bb", windows = "ami-0db3da240b7b9de42", ubuntu2404amd64 = "ami-03c75907c9054b357", ubuntu2404arm64 = "ami-0777e064a76b3efd5", windows2025 = "ami-08b65abd9b89d2473" }
    us-west-2                    = { linuxamd64 = "ami-0e64ec1662558f1ee", linuxarm64 = "ami-0bb82e0ce903273c7", windows = "ami-0e3ff50119712a97f", ubuntu2404amd64 = "ami-05939a47a14ac2453", ubuntu2404arm64 = "ami-0aafa2125177ce7a5", windows2025 = "ami-041c2ae2ccef73a69" }
    af-south-1                   = { linuxamd64 = "ami-0fc1edb894939de32", linuxarm64 = "ami-066f49430877e6fb3", windows = "ami-0892611ec56bf761b", ubuntu2404amd64 = "ami-0e257cf24940df2ce", ubuntu2404arm64 = "ami-02f74456471c4cfc2", windows2025 = "ami-044c3e782329db8b6" }
    ap-east-1                    = { linuxamd64 = "ami-09be0fbcd8e3d2d7c", linuxarm64 = "ami-0d1a28e12d21e3ca8", windows = "ami-0a5f20027f7d643ed", ubuntu2404amd64 = "ami-0f3bfb15f6dccd7ab", ubuntu2404arm64 = "ami-081dbf9b01b6d7cce", windows2025 = "ami-059b2c8758306eed7" }
    ap-south-1                   = { linuxamd64 = "ami-040128f0eb781fc64", linuxarm64 = "ami-0a2a3b0a0eb9a7cf1", windows = "ami-06142146828dec36c", ubuntu2404amd64 = "ami-07649fd0f11bb3a95", ubuntu2404arm64 = "ami-0bf627bd3d0770d08", windows2025 = "ami-057f1f238398a8381" }
    ap-northeast-2               = { linuxamd64 = "ami-0c8bbd5cc0d786486", linuxarm64 = "ami-09d7faafa25b69d9f", windows = "ami-09d0810ce4742c267", ubuntu2404amd64 = "ami-04471710b8dd2170d", ubuntu2404arm64 = "ami-04bc3185e0b85a969", windows2025 = "ami-0d02df9b371453229" }
    ap-northeast-1               = { linuxamd64 = "ami-06ac7d70aefd1ba27", linuxarm64 = "ami-04908d54a6c1cc5e5", windows = "ami-0144a85742e7da001", ubuntu2404amd64 = "ami-03033ede92c29d1b7", ubuntu2404arm64 = "ami-0598559e65129d219", windows2025 = "ami-064373058d71f6161" }
    ap-southeast-2               = { linuxamd64 = "ami-0f3bf72c98ea475e9", linuxarm64 = "ami-00d0eea1687bc1ec1", windows = "ami-0975b86fefc632248", ubuntu2404amd64 = "ami-094c71dba3cd144f9", ubuntu2404arm64 = "ami-07641402921c95af5", windows2025 = "ami-032fdc3de80a657a8" }
    ap-southeast-1               = { linuxamd64 = "ami-07e011428e894dd17", linuxarm64 = "ami-03c1ed3e6a5683e39", windows = "ami-0d7432187e9813679", ubuntu2404amd64 = "ami-0291b41c63449cc7a", ubuntu2404arm64 = "ami-08da0502730cbb242", windows2025 = "ami-078e03b792bf0e931" }
    ca-central-1                 = { linuxamd64 = "ami-034bd9f4f61e37364", linuxarm64 = "ami-097a6fc0e23e84c9c", windows = "ami-01aff5b7449f4e055", ubuntu2404amd64 = "ami-0c55a8021ef4574ee", ubuntu2404arm64 = "ami-06f3ffb915f41aff9", windows2025 = "ami-00c25a9e8bc80318e" }
    eu-central-1                 = { linuxamd64 = "ami-07083e45416b74987", linuxarm64 = "ami-0d3f57b4b93431bee", windows = "ami-01fc54cf79807e084", ubuntu2404amd64 = "ami-06935e2b71baa42c8", ubuntu2404arm64 = "ami-08b292f9b62a56baa", windows2025 = "ami-088726527a88906e3" }
    eu-west-1                    = { linuxamd64 = "ami-07eec30c913fd24d9", linuxarm64 = "ami-0087ac837ea78d709", windows = "ami-0a75ccf29de2f3514", ubuntu2404amd64 = "ami-0143ea2e3d8161e52", ubuntu2404arm64 = "ami-04eea10178eb8aa47", windows2025 = "ami-0fd3adfc2dfac2455" }
    eu-west-2                    = { linuxamd64 = "ami-04b8fc108379f1ebd", linuxarm64 = "ami-07d10d796a7db935b", windows = "ami-0732c9989a1f3b03d", ubuntu2404amd64 = "ami-004732fe69496cca5", ubuntu2404arm64 = "ami-0e27f2a8ca74f0e48", windows2025 = "ami-0bd6b92c8d39c55b4" }
    eu-south-1                   = { linuxamd64 = "ami-0e63366ff6c259a2a", linuxarm64 = "ami-010da6fc5db42d7af", windows = "ami-0a48fdb4622e88e1d", ubuntu2404amd64 = "ami-05e10a29618bd1220", ubuntu2404arm64 = "ami-0effa0223b9ec17a0", windows2025 = "ami-08ff3ed499a3f29f4" }
    eu-west-3                    = { linuxamd64 = "ami-00e3ddfa39b9de867", linuxarm64 = "ami-0623cab06357c2187", windows = "ami-033c98772ffa15cd6", ubuntu2404amd64 = "ami-0bd0fca3a8c8583ef", ubuntu2404arm64 = "ami-026d649d3811165a8", windows2025 = "ami-03f2e5501c4591fe6" }
    eu-north-1                   = { linuxamd64 = "ami-092b01851a8b13369", linuxarm64 = "ami-0e3277aa72b9dad93", windows = "ami-06d11afa310a51216", ubuntu2404amd64 = "ami-0130f91c7e38416fe", ubuntu2404arm64 = "ami-0fd5b81b20d14923f", windows2025 = "ami-0bef4e41041025fd4" }
    sa-east-1                    = { linuxamd64 = "ami-0a1bef0b1b7d9d581", linuxarm64 = "ami-04b6af45aa3ea08b1", windows = "ami-0ac78d43cca999803", ubuntu2404amd64 = "ami-0a52c448a16f2a73c", ubuntu2404arm64 = "ami-0f80e9f3a6af299e4", windows2025 = "ami-00ef81262fe8d68ca" }
    cloudformation_stack_version = "v7.20.0"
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
  managed_linux            = !local.is_windows && var.custom_user_data == ""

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
  asg_name_prefix = "${local.stack_name_full}-asg-"

  # The first replacement after upgrading drains the former fixed-name group.
  shutdown_asg_names = ["${local.stack_name_full}-asg", "${local.asg_name_prefix}*"]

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
