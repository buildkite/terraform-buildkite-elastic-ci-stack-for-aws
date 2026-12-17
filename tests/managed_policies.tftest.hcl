mock_provider "aws" {
  mock_data "aws_region" {
    override_during = plan
    defaults = {
      id     = "us-east-1"
      region = "us-east-1"
    }
  }

  mock_data "aws_caller_identity" {
    override_during = plan
    defaults = {
      account_id = "123456789012"
      arn        = "arn:aws:iam::123456789012:user/test"
      user_id    = "test"
    }
  }

  mock_data "aws_partition" {
    override_during = plan
    defaults = {
      partition  = "aws"
      dns_suffix = "amazonaws.com"
    }
  }

  mock_data "aws_availability_zones" {
    override_during = plan
    defaults = {
      names = ["us-east-1a", "us-east-1b"]
    }
  }
}

mock_provider "archive" {}

mock_provider "random" {
  mock_resource "random_id" {
    override_during = plan
    defaults = {
      hex = "01234567"
    }
  }
}

run "managed_policy_created_in_same_plan" {
  command = plan

  module {
    source = "./tests/fixtures/same-plan-managed-policy"
  }
}

run "managed_policy_arns_keep_arn_keys" {
  command = plan

  variables {
    buildkite_agent_token = "test-token"
    managed_policy_arns = [
      "arn:aws:iam::aws:policy/CloudWatchAgentServerPolicy",
      "arn:aws:iam::123456789012:policy/deploy",
      "arn:aws:iam::aws:policy/CloudWatchAgentServerPolicy",
    ]
    managed_policies = {
      build = "arn:aws:iam::123456789012:policy/build"
    }
  }

  # Existing stacks have list attachments keyed by ARN. Re-keying them would
  # detach and re-attach every policy on upgrade.
  assert {
    condition = toset(keys(aws_iam_role_policy_attachment.instance_managed_policies)) == toset([
      "arn:aws:iam::aws:policy/CloudWatchAgentServerPolicy",
      "arn:aws:iam::123456789012:policy/deploy",
      "build",
    ])
    error_message = "managed_policy_arns attachments should stay keyed by ARN, and managed_policies attachments by their map key."
  }

  assert {
    condition     = aws_iam_role_policy_attachment.instance_managed_policies["build"].policy_arn == "arn:aws:iam::123456789012:policy/build"
    error_message = "managed_policies attachments should attach the mapped ARN."
  }
}

run "rejects_policy_in_both_inputs" {
  command = plan

  variables {
    buildkite_agent_token = "test-token"
    managed_policy_arns   = ["arn:aws:iam::123456789012:policy/deploy"]
    managed_policies = {
      deploy = "arn:aws:iam::123456789012:policy/deploy"
    }
  }

  expect_failures = [aws_iam_role_policy_attachment.instance_managed_policies]
}

run "rejects_managed_policies_key_that_replaces_list_arn" {
  command = plan

  variables {
    buildkite_agent_token = "test-token"
    managed_policy_arns   = ["arn:aws:iam::123456789012:policy/deploy"]
    managed_policies = {
      "arn:aws:iam::123456789012:policy/deploy" = "arn:aws:iam::123456789012:policy/other"
    }
  }

  expect_failures = [aws_iam_role_policy_attachment.instance_managed_policies]
}

run "allows_managed_policies_key_matching_list_arn" {
  command = plan

  variables {
    buildkite_agent_token = "test-token"
    managed_policy_arns   = ["arn:aws:iam::123456789012:policy/deploy"]
    managed_policies = {
      "arn:aws:iam::123456789012:policy/deploy" = "arn:aws:iam::123456789012:policy/deploy"
    }
  }

  # The README's migration path: keeping the ARN as the key keeps the
  # existing attachment's state address.
  assert {
    condition = { for key, attachment in aws_iam_role_policy_attachment.instance_managed_policies : key => attachment.policy_arn } == {
      "arn:aws:iam::123456789012:policy/deploy" = "arn:aws:iam::123456789012:policy/deploy"
    }
    error_message = "A managed_policies entry keyed by its own ARN should merge with the matching managed_policy_arns entry."
  }
}

run "readonly_pullthrough_adds_cache_access_without_push" {
  command = plan

  variables {
    buildkite_agent_token = "test-token"
    ecr_access_policy     = "readonly-pullthrough"
  }

  assert {
    condition     = aws_iam_role_policy_attachment.instance_ecr_policy[0].policy_arn == "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryReadOnly"
    error_message = "Read-only pull-through should retain the ECR read-only managed policy."
  }

  assert {
    condition = toset(flatten(jsondecode(aws_iam_role_policy.ecr_pullthrough_policy[0].policy).Statement[*].Action)) == toset([
      "ecr:CreateRepository",
      "ecr:BatchImportUpstreamImage",
      "ecr:GetImageCopyStatus",
    ])
    error_message = "The inline policy should grant only cache actions, without image push permissions."
  }

  assert {
    condition     = jsondecode(aws_iam_role_policy.ecr_pullthrough_policy[0].policy).Statement[0].Resource == "*"
    error_message = "Omitting prefixes must preserve the existing wildcard resource."
  }
}

run "poweruser_pullthrough_retains_push_access" {
  command = plan

  variables {
    buildkite_agent_token = "test-token"
    ecr_access_policy     = "poweruser-pullthrough"
  }

  assert {
    condition     = aws_iam_role_policy_attachment.instance_ecr_policy[0].policy_arn == "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryPowerUser"
    error_message = "Power user pull-through should retain push access through the ECR PowerUser managed policy."
  }

  assert {
    condition     = jsondecode(aws_iam_role_policy.ecr_pullthrough_policy[0].policy).Statement[0].Resource == "*"
    error_message = "Power user pull-through should retain the wildcard cache policy by default."
  }
}

run "readonly_pullthrough_limits_cache_to_one_namespace" {
  command = plan

  variables {
    buildkite_agent_token               = "test-token"
    ecr_access_policy                   = "readonly-pullthrough"
    ecr_pullthrough_repository_prefixes = ["docker-hub"]
  }

  assert {
    condition = jsondecode(aws_iam_role_policy.ecr_pullthrough_policy[0].policy).Statement[0].Resource == [
      "arn:aws:ecr:us-east-1:123456789012:repository/docker-hub/*",
    ]
    error_message = "The cache grant must exclude sibling namespaces such as docker-hub-private."
  }
}

run "poweruser_pullthrough_limits_cache_to_multiple_namespaces" {
  command = plan

  variables {
    buildkite_agent_token               = "test-token"
    ecr_access_policy                   = "poweruser-pullthrough"
    ecr_pullthrough_repository_prefixes = ["docker-hub", "public/ghcr"]
  }

  assert {
    condition = toset(jsondecode(aws_iam_role_policy.ecr_pullthrough_policy[0].policy).Statement[0].Resource) == toset([
      "arn:aws:ecr:us-east-1:123456789012:repository/docker-hub/*",
      "arn:aws:ecr:us-east-1:123456789012:repository/public/ghcr/*",
    ])
    error_message = "Only the configured namespaces should receive cache permissions."
  }
}

run "custom_role_does_not_receive_cache_permissions" {
  command = plan

  variables {
    buildkite_agent_token               = "test-token"
    instance_role_arn                   = "arn:aws:iam::123456789012:role/custom"
    ecr_access_policy                   = "readonly-pullthrough"
    ecr_pullthrough_repository_prefixes = ["docker-hub"]
  }

  assert {
    condition     = length(aws_iam_role_policy.ecr_pullthrough_policy) == 0 && length(aws_iam_role_policy_attachment.instance_ecr_policy) == 0
    error_message = "Configuring prefixes must not attach policies to a custom role."
  }
}

run "rejects_empty_cache_prefix" {
  command = plan

  variables {
    buildkite_agent_token               = "test-token"
    ecr_pullthrough_repository_prefixes = ["docker-hub", ""]
  }

  expect_failures = [var.ecr_pullthrough_repository_prefixes]
}

run "rejects_wildcard_cache_prefix" {
  command = plan

  variables {
    buildkite_agent_token               = "test-token"
    ecr_pullthrough_repository_prefixes = ["public/*"]
  }

  expect_failures = [var.ecr_pullthrough_repository_prefixes]
}

run "accepts_longest_cache_namespace" {
  command = plan

  variables {
    buildkite_agent_token               = "test-token"
    ecr_access_policy                   = "readonly-pullthrough"
    ecr_pullthrough_repository_prefixes = [format("%0254d", 0)]
  }
}

run "rejects_cache_prefix_without_room_for_a_repository" {
  command = plan

  variables {
    buildkite_agent_token               = "test-token"
    ecr_access_policy                   = "readonly-pullthrough"
    ecr_pullthrough_repository_prefixes = [format("%0255d", 0)]
  }

  expect_failures = [var.ecr_pullthrough_repository_prefixes]
}
