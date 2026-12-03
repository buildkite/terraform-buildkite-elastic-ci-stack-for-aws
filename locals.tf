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
    us-east-1                    = { linuxamd64 = "ami-0bd8456e2b7a5e65d", linuxarm64 = "ami-0e4c9a45886e923c2", windows = "ami-0eb72a486bae7a048", ubuntu2404amd64 = "ami-0fa901ec74d9ef4e4", ubuntu2404arm64 = "ami-099a570d08429d2c3", windows2025 = "ami-0c1a95ed254c304b7" }
    us-east-2                    = { linuxamd64 = "ami-02ed262ed720c8757", linuxarm64 = "ami-028156cb681a9e383", windows = "ami-030e17c7593a99f2f", ubuntu2404amd64 = "ami-0ea1b3c125e830e09", ubuntu2404arm64 = "ami-02c284133c099af8a", windows2025 = "ami-0d2300832953f8f97" }
    us-west-1                    = { linuxamd64 = "ami-06ac0174265995080", linuxarm64 = "ami-05d1cd62c6edb3f0c", windows = "ami-0e850a1ec65458e2f", ubuntu2404amd64 = "ami-02506c9758255d6cc", ubuntu2404arm64 = "ami-0dbeb7d911a2a1d1a", windows2025 = "ami-0ba386f82e7b4ef94" }
    us-west-2                    = { linuxamd64 = "ami-049ae1eefc1dd2781", linuxarm64 = "ami-0bacd204614f46ad7", windows = "ami-077439750af669ecd", ubuntu2404amd64 = "ami-0c1fd78f3d313bd41", ubuntu2404arm64 = "ami-0fa08dfba8f8b7a86", windows2025 = "ami-0cb3cff3dba77329e" }
    af-south-1                   = { linuxamd64 = "ami-07885eb229ae4e247", linuxarm64 = "ami-0cd10816696b3616b", windows = "ami-048bf124534e562bb", ubuntu2404amd64 = "ami-033b3feb97862f825", ubuntu2404arm64 = "ami-079ba8f49b4bd30bc", windows2025 = "ami-0505e3c41a0209f8f" }
    ap-east-1                    = { linuxamd64 = "ami-01e7e399eefce7134", linuxarm64 = "ami-0bfb2034fb83522a7", windows = "ami-007b1df8d14420bb0", ubuntu2404amd64 = "ami-03d50d6daf25ec527", ubuntu2404arm64 = "ami-00e6b8e81787e4d5c", windows2025 = "ami-08ed788a1d416507a" }
    ap-south-1                   = { linuxamd64 = "ami-0aa667b527ddafbe4", linuxarm64 = "ami-086bfef83b9abc006", windows = "ami-0983c9c94fc859284", ubuntu2404amd64 = "ami-085c38e5158a2d156", ubuntu2404arm64 = "ami-03093bb8b0777d602", windows2025 = "ami-05cdddbc0d0bed471" }
    ap-northeast-2               = { linuxamd64 = "ami-03b874fd308a78158", linuxarm64 = "ami-0d4234d5dbc764cad", windows = "ami-0e11c3e01074444d8", ubuntu2404amd64 = "ami-090cb28577edb2b95", ubuntu2404arm64 = "ami-05cfe4442cfdf3091", windows2025 = "ami-06c17e7005f0c0b4c" }
    ap-northeast-1               = { linuxamd64 = "ami-015e456ca52e65159", linuxarm64 = "ami-0e8ab26f553a3168e", windows = "ami-04cf071265f200103", ubuntu2404amd64 = "ami-0aaa338a2f07034a4", ubuntu2404arm64 = "ami-06e2f1f6fbdd19280", windows2025 = "ami-0c5b58817f8ae7419" }
    ap-southeast-2               = { linuxamd64 = "ami-002fb014312bf4180", linuxarm64 = "ami-0df2a24f22fb5668a", windows = "ami-03fc8d7def72ae2d0", ubuntu2404amd64 = "ami-0788805a7bfcec21e", ubuntu2404arm64 = "ami-05ee3d026e8d36079", windows2025 = "ami-08c88e3aba192234a" }
    ap-southeast-1               = { linuxamd64 = "ami-02f61b7cda19d9dae", linuxarm64 = "ami-0503f4d5fdd7362ce", windows = "ami-0fa004604845abc1e", ubuntu2404amd64 = "ami-058c4997a63b4927f", ubuntu2404arm64 = "ami-06bc8cb2ff18f1009", windows2025 = "ami-0b1b51611762ee458" }
    ca-central-1                 = { linuxamd64 = "ami-09a825f1798b29e66", linuxarm64 = "ami-05d019dcde69f0cd7", windows = "ami-0c8fc02c221a5f4e5", ubuntu2404amd64 = "ami-01d0a64d26255fc33", ubuntu2404arm64 = "ami-0640c54d12179bfca", windows2025 = "ami-0d19f0c5048fba4e8" }
    eu-central-1                 = { linuxamd64 = "ami-037cbaf350e83c180", linuxarm64 = "ami-0ea9439aabd566e45", windows = "ami-0c09117ba6fdc7bbe", ubuntu2404amd64 = "ami-048d098064fb6667c", ubuntu2404arm64 = "ami-0cb8398173ad1086f", windows2025 = "ami-0e1ddf442ef41a22a" }
    eu-west-1                    = { linuxamd64 = "ami-04c7b19dd04d9b117", linuxarm64 = "ami-0c3864adbd46904f7", windows = "ami-0c246347248d3eff6", ubuntu2404amd64 = "ami-09f165482efaa4e08", ubuntu2404arm64 = "ami-0a3b7f9733d4efb5f", windows2025 = "ami-0be3496274b5caf7b" }
    eu-west-2                    = { linuxamd64 = "ami-04d3e52c307d0e1d1", linuxarm64 = "ami-08307d92cf02687f4", windows = "ami-0e0a387d00163b94c", ubuntu2404amd64 = "ami-0e42e32c4b8f2276b", ubuntu2404arm64 = "ami-0f087a95d4c8078be", windows2025 = "ami-0596c3833dd40c5bc" }
    eu-south-1                   = { linuxamd64 = "ami-0cf2e5337530236a0", linuxarm64 = "ami-0d9a18a3bc443112f", windows = "ami-0b08a99f62bd3f06d", ubuntu2404amd64 = "ami-077216f042cb30a08", ubuntu2404arm64 = "ami-083babc44a5d49d14", windows2025 = "ami-065036b44efc76c0c" }
    eu-west-3                    = { linuxamd64 = "ami-036278d0a6b875957", linuxarm64 = "ami-097348a887388f662", windows = "ami-08cd06bdd17ae3c7d", ubuntu2404amd64 = "ami-05c63f5f2528ff2d7", ubuntu2404arm64 = "ami-0805307c3d2559a04", windows2025 = "ami-0fce007dabbcf5bf1" }
    eu-north-1                   = { linuxamd64 = "ami-01318b297abd039d6", linuxarm64 = "ami-0c3e4bf026b78fbdc", windows = "ami-0399914ade62995d4", ubuntu2404amd64 = "ami-0f064c9d4d27508ec", ubuntu2404arm64 = "ami-03487bf03b221b97e", windows2025 = "ami-0ef123550a34fd12a" }
    sa-east-1                    = { linuxamd64 = "ami-035bc631d8a93a562", linuxarm64 = "ami-03dda9e5613fb635f", windows = "ami-0275ad56b5c2373e5", ubuntu2404amd64 = "ami-0b14f8a4e9210d009", ubuntu2404arm64 = "ami-0729e24b9a5979122", windows2025 = "ami-0313d4400ac7914ab" }
    cloudformation_stack_version = "v7.16.0"
  }

  # Region-specific Lambda deployment bucket
  # us-east-1 uses "buildkite-lambdas", all other regions append the region suffix
  agent_scaler_s3_bucket         = data.aws_region.current.region == "us-east-1" ? "buildkite-lambdas" : "buildkite-lambdas-${data.aws_region.current.region}"
  buildkite_agent_scaler_version = "1.16.1"
  # Created and updated by the scaler itself, as in the upstream scaler template
  scaler_last_scale_in_parameter = "/buildkite-agent-scaler/${local.stack_name_full}/last-scale-in"
  # Attribute-based instance type selection replaces the instance_types list
  # with a single InstanceRequirements override on the Auto Scaling group.
  # https://docs.aws.amazon.com/autoscaling/ec2/userguide/create-mixed-instances-group-attribute-based-instance-type-selection.html
  use_instance_requirements = var.instance_requirements != null

  # Detect ARM and burstable instances from instance type family
  instance_type_family = split(".", split(",", var.instance_types)[0])[0]

  # ARM (AWS Graviton) families carry a "g" in the options position, right after
  # the generation digit (e.g. c8gd, m8gn, r8gb, x8g, i8g, hpc7g, g5g, x2gd). a1
  # is the original Graviton1 family and predates this convention, so it has no "g".
  # https://docs.aws.amazon.com/ec2/latest/instancetypes/instance-type-names.html
  #
  # With instance requirements, Auto Scaling launches instance types that match
  # the architecture of the launch template's AMI, so the AMI comes from
  # instance_architecture (x86_64 by default) rather than from an instance type.
  # https://docs.aws.amazon.com/autoscaling/ec2/APIReference/API_InstanceRequirements.html
  is_arm_instance = var.instance_architecture != null ? var.instance_architecture == "arm64" : (
    local.use_instance_requirements ? false : (
      local.instance_type_family == "a1" ||
      can(regex("^[a-z]+[0-9]+g", local.instance_type_family))
    )
  )

  # Burstable (T series) instances earn and spend CPU credits. The "t" series
  # letter in the first position identifies them (t2, t3, t3a, t4g).
  # https://docs.aws.amazon.com/ec2/latest/instancetypes/instance-type-names.html
  #
  # The AWS provider sends a launch template's CreditSpecification only when the
  # template's instance type is burstable. With instance requirements the
  # template has no instance type, so cpu_credits is not applied and T instances
  # use the account's default credit specification.
  # https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/burstable-performance-instances-how-to.html
  is_burstable_instance = local.use_instance_requirements ? false : can(regex("^t[0-9]", local.instance_type_family))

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
