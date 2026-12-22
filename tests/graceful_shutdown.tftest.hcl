mock_provider "aws" {
  override_during = plan

  mock_data "aws_region" {
    defaults = { region = "us-east-1" }
  }
  mock_data "aws_partition" {
    defaults = { partition = "aws" }
  }
  mock_data "aws_caller_identity" {
    defaults = { account_id = "123456789012" }
  }
  mock_data "aws_availability_zones" {
    defaults = { names = ["us-east-1a", "us-east-1b"] }
  }
  mock_resource "aws_autoscaling_group" {
    defaults = { name = "ci-01234567-asg-new" }
  }
}

mock_provider "archive" {}
mock_provider "random" {
  mock_resource "random_id" {
    override_during = plan
    defaults        = { hex = "01234567" }
  }
}

run "shutdown_tracks_group_without_requesting_a_drain_on_create" {
  command = plan

  variables {
    stack_name                               = "ci"
    buildkite_agent_token                    = "test-token"
    buildkite_agent_enable_graceful_shutdown = true
    min_size                                 = 1
    max_size                                 = 1
  }

  assert {
    condition = (
      aws_lambda_invocation.stop_buildkite_agents_on_replacement[0].lifecycle_scope == "CRUD" &&
      aws_lambda_invocation.stop_buildkite_agents_on_replacement[0].triggers["asg"] == "ci-01234567-asg-new" &&
      aws_lambda_function.stop_buildkite_agents[0].environment[0].variables["CURRENT_ASG"] == "ci-01234567-asg-new" &&
      jsondecode(aws_lambda_invocation.stop_buildkite_agents_on_replacement[0].input) == {
        AutoScalingGroupName = "ci-01234567-asg-new"
        ManagedLinux         = true
      }
    )
    error_message = "Replacing the group must replace its invocation and tell the stop Lambda which group to leave running."
  }

  assert {
    condition = (
      aws_autoscaling_group.agent_auto_scale_group.timeouts.delete == "60m" &&
      anytrue([for tag in aws_autoscaling_group.agent_auto_scale_group.tag :
        tag.key == "BuildkiteGracefulShutdown" && tag.value == "true" && !tag.propagate_at_launch
      ])
    )
    error_message = "Existing groups need an in-place tag update to persist the longer delete timeout."
  }

  assert {
    condition = (
      toset(jsondecode(aws_iam_role_policy.stop_buildkite_agents_modify_asg[0].policy).Statement[0].Action) == toset([
        "autoscaling:SuspendProcesses", "autoscaling:UpdateAutoScalingGroup"
      ])
    )
    error_message = "The stop Lambda must be able to suspend termination while Terraform waits for agents to exit."
  }

  assert {
    condition = (
      toset(jsondecode(aws_iam_role_policy.stop_buildkite_agents_modify_asg[0].policy).Statement[1].Action) == toset([
        "autoscaling:DescribeAutoScalingGroups", "ssm:ListCommandInvocations"
      ]) &&
      jsondecode(aws_iam_role_policy.stop_buildkite_agents_modify_asg[0].policy).Statement[1].Resource == "*"
    )
    error_message = "Only the reads needed to check group membership and SSM delivery should have wildcard access."
  }

  assert {
    condition = (
      toset(jsondecode(aws_iam_role_policy.stop_buildkite_agents_modify_asg[0].policy).Statement[0].Resource) == toset([
        "arn:aws:autoscaling:us-east-1:123456789012:autoScalingGroup:*:autoScalingGroupName/ci-01234567-asg",
        "arn:aws:autoscaling:us-east-1:123456789012:autoScalingGroup:*:autoScalingGroupName/ci-01234567-asg-*",
      ]) &&
      toset(jsondecode(aws_iam_role_policy.stop_buildkite_agents_ssm_instances[0].policy).Statement[0].Condition.StringLike["aws:ResourceTag/aws:autoscaling:groupName"]) == toset(["ci-01234567-asg", "ci-01234567-asg-*"])
    )
    error_message = "The stop role must target this stack's original and generated groups only."
  }
}

run "custom_bootstrap_does_not_wait_for_stack_ami_shutdown" {
  command = plan

  variables {
    buildkite_agent_token                    = "test-token"
    buildkite_agent_enable_graceful_shutdown = true
    custom_user_data                         = "#!/bin/bash\nexit 0"
  }

  assert {
    condition = (
      !jsondecode(aws_lambda_invocation.stop_buildkite_agents_on_replacement[0].input).ManagedLinux &&
      aws_autoscaling_group.agent_auto_scale_group.timeouts.delete == null
    )
    error_message = "Custom bootstrap scripts need not install the stack's agent service or termination script."
  }
}
