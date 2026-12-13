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
    us-east-1                    = { linuxamd64 = "ami-031d0f6977a6b9087", linuxarm64 = "ami-02531a9e3d130084e", windows = "ami-064450cc59ca1b6e4", ubuntu2404amd64 = "ami-0484ed2ef9a720341", ubuntu2404arm64 = "ami-02344d5f01fbb4bfd", windows2025 = "ami-07258e209cc6e39a6" }
    us-east-2                    = { linuxamd64 = "ami-0929f8fd7b590e3f9", linuxarm64 = "ami-051d0076bf1833d62", windows = "ami-0a54ffc807eedcaf4", ubuntu2404amd64 = "ami-077580461450b09d1", ubuntu2404arm64 = "ami-0f5036702750c7d34", windows2025 = "ami-01c7d213f2f8dee5d" }
    us-west-1                    = { linuxamd64 = "ami-03519fb15c48a1a05", linuxarm64 = "ami-08debbdecec4a2a45", windows = "ami-01caef2cedbbcefcf", ubuntu2404amd64 = "ami-072a56f308987688d", ubuntu2404arm64 = "ami-0b955878f8e998155", windows2025 = "ami-0986bc88c0930f600" }
    us-west-2                    = { linuxamd64 = "ami-0b6bc54f45898515a", linuxarm64 = "ami-03272a5eb43fc3a98", windows = "ami-034485ac1b38ba599", ubuntu2404amd64 = "ami-0f84ab7bec8ff99e9", ubuntu2404arm64 = "ami-0c919d74b82365e63", windows2025 = "ami-02219b795e13577d6" }
    af-south-1                   = { linuxamd64 = "ami-0b4202e258c00058c", linuxarm64 = "ami-0ae55c120e0103576", windows = "ami-04423fa73fd86d9a7", ubuntu2404amd64 = "ami-03bacc0e8921bacc4", ubuntu2404arm64 = "ami-01cf279905f84846c", windows2025 = "ami-0a1f0346f0358a530" }
    ap-east-1                    = { linuxamd64 = "ami-0a96b49231e5d7205", linuxarm64 = "ami-05e99904b1dbb6f94", windows = "ami-0b03f8d60a747ef37", ubuntu2404amd64 = "ami-0432399f4d231df71", ubuntu2404arm64 = "ami-05f6cd19ee84134aa", windows2025 = "ami-0df19a21e46b9ee48" }
    ap-south-1                   = { linuxamd64 = "ami-033e670bd7dc59008", linuxarm64 = "ami-08cb06717944d4e2a", windows = "ami-0bd37db747336a5ba", ubuntu2404amd64 = "ami-082ab50891c757048", ubuntu2404arm64 = "ami-067fdc3b4b949a97e", windows2025 = "ami-01e1aa93f536e0936" }
    ap-northeast-2               = { linuxamd64 = "ami-065126337962b6aaf", linuxarm64 = "ami-0c2a29b40aee97b09", windows = "ami-0a34b227ffa26fac3", ubuntu2404amd64 = "ami-016ac5d638a004744", ubuntu2404arm64 = "ami-04eed4200a9cdc951", windows2025 = "ami-047604f561bdc9f1e" }
    ap-northeast-1               = { linuxamd64 = "ami-0031e3ee19e747cea", linuxarm64 = "ami-031070c0ec0701659", windows = "ami-001ed2d395205c2b6", ubuntu2404amd64 = "ami-0df4654fd3b00e4b6", ubuntu2404arm64 = "ami-0b3943a9d2e7aaadd", windows2025 = "ami-0020fd2a9acc6ebc2" }
    ap-southeast-2               = { linuxamd64 = "ami-0ebb6154f4c5cc02d", linuxarm64 = "ami-0e7150468d857b02f", windows = "ami-03f242a192124a78b", ubuntu2404amd64 = "ami-00104631fc11acdec", ubuntu2404arm64 = "ami-0ebeea91dd1b4240f", windows2025 = "ami-09840de4ff02e04aa" }
    ap-southeast-1               = { linuxamd64 = "ami-0b142090e8c12aca0", linuxarm64 = "ami-00500ab298de19884", windows = "ami-00e864b732bcaaaa0", ubuntu2404amd64 = "ami-0164892d7da6f1fed", ubuntu2404arm64 = "ami-0c63a6e92b7c384a1", windows2025 = "ami-08d0200fee56497eb" }
    ca-central-1                 = { linuxamd64 = "ami-00b0a6dd1abfdd113", linuxarm64 = "ami-09b476bc266f50cab", windows = "ami-0fd1fc18c95b504be", ubuntu2404amd64 = "ami-0e57e4e3995738c75", ubuntu2404arm64 = "ami-0bb220143b0f61004", windows2025 = "ami-0105ec90d78ea2075" }
    eu-central-1                 = { linuxamd64 = "ami-05456dda7a5e1513b", linuxarm64 = "ami-044f2a1cb46426246", windows = "ami-06df78af19c4ac6da", ubuntu2404amd64 = "ami-0c71e3c2a8ea675fb", ubuntu2404arm64 = "ami-09fcdabdfa2b70cb9", windows2025 = "ami-086d260aa5632e23a" }
    eu-west-1                    = { linuxamd64 = "ami-08b4f8298bcf6554f", linuxarm64 = "ami-06bec1ca0358260e5", windows = "ami-0d9b70d85c573c447", ubuntu2404amd64 = "ami-0d19ebb874e84c431", ubuntu2404arm64 = "ami-06fe4822a278fa839", windows2025 = "ami-0fe51d378c93ed4e4" }
    eu-west-2                    = { linuxamd64 = "ami-0a399f592f6c477bd", linuxarm64 = "ami-0151e8131c8062e4e", windows = "ami-09a3e822494d3c062", ubuntu2404amd64 = "ami-0a1ccd4794c068e13", ubuntu2404arm64 = "ami-0123917cf198c697f", windows2025 = "ami-0bb6c71b3622c02be" }
    eu-south-1                   = { linuxamd64 = "ami-03ff4451cb193fcdc", linuxarm64 = "ami-0beebcb5a44cfb5a9", windows = "ami-0139d83a4ef21ac99", ubuntu2404amd64 = "ami-0f59a9da407483e84", ubuntu2404arm64 = "ami-0d997d2b8b27460de", windows2025 = "ami-063b4b8d5fd797fe3" }
    eu-west-3                    = { linuxamd64 = "ami-03b52baba22fe4e5f", linuxarm64 = "ami-0550efcf2477b026e", windows = "ami-0991fd936efdc3803", ubuntu2404amd64 = "ami-09d28626aefdfecde", ubuntu2404arm64 = "ami-0be4c1a2a83ee5927", windows2025 = "ami-09756b2db1975955a" }
    eu-north-1                   = { linuxamd64 = "ami-02dbcb6a8964cdb7f", linuxarm64 = "ami-02e9df5cb292d7baf", windows = "ami-0b11caa846acc4c32", ubuntu2404amd64 = "ami-087fce2f2acc190eb", ubuntu2404arm64 = "ami-06ad4ae8eef0b2dc1", windows2025 = "ami-09573d487d27c1ca7" }
    sa-east-1                    = { linuxamd64 = "ami-0322db783edba2f20", linuxarm64 = "ami-00cfe9df311610fac", windows = "ami-0886580207604bfc9", ubuntu2404amd64 = "ami-0301df6d00699b98d", ubuntu2404arm64 = "ami-08c44b359ef79db5b", windows2025 = "ami-0b840105098e1d016" }
    cloudformation_stack_version = "v7.18.1"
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
