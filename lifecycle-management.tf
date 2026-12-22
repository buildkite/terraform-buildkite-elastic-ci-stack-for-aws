# Disables AZ Rebalancing on the agent ASG to prevent mid-job termination
#tfsec:ignore:aws-lambda-enable-tracing X-Ray tracing is optional and can be enabled by users if required for debugging
resource "aws_lambda_function" "az_rebalancing_suspender" {
  function_name = "${local.stack_name_full}-az-rebalancing-suspender"
  description   = "Disables AZ Rebalancing on the agent ASG."
  role          = local.use_custom_asg_process_suspender_role ? var.asg_process_suspender_role_arn : aws_iam_role.asg_process_suspender[0].arn
  handler       = "index.handler"
  runtime       = "python3.13"
  architectures = [var.lambda_architecture]
  timeout       = 30

  filename         = data.archive_file.az_rebalancing_suspender.output_path
  source_code_hash = data.archive_file.az_rebalancing_suspender.output_base64sha256

  tags = local.common_tags
}

data "archive_file" "az_rebalancing_suspender" {
  type        = "zip"
  output_path = "${path.module}/.terraform/lambda/${local.stack_name_full}-az-rebalancing-suspender.zip"

  source {
    content  = <<-PYTHON
      import boto3
      import json

      def handler(event, context):
        print(f"Received event: {json.dumps(event)}")

        try:
          # For Terraform invocations, we only care about Create/Update (not Delete)
          request_type = event.get('RequestType', 'Create')

          if request_type == 'Delete':
            print("Delete request - skipping AZ rebalancing suspension")
            return {'statusCode': 200, 'body': 'Success'}

          # Suspend AZ Rebalancing
          client = boto3.client('autoscaling')
          props = event.get('ResourceProperties', {})
          asg_name = props.get('AutoScalingGroupName')

          if not asg_name:
            raise ValueError("AutoScalingGroupName is required in ResourceProperties")

          print(f"Suspending AZ Rebalancing for ASG: {asg_name}")
          response = client.suspend_processes(
            AutoScalingGroupName=asg_name,
            ScalingProcesses=['AZRebalance']
          )

          print(f"Successfully suspended AZ Rebalancing: {response}")
          return {'statusCode': 200, 'body': 'Success'}

        except Exception as err:
          print(f'ERROR: {err}')
          raise
    PYTHON
    filename = "index.py"
  }
}

# Lambda invocation to suspend AZ rebalancing
resource "aws_lambda_invocation" "suspend_az_rebalance" {
  function_name = aws_lambda_function.az_rebalancing_suspender.function_name

  input = jsonencode({
    RequestType = "Create"
    ResourceProperties = {
      AutoScalingGroupName = aws_autoscaling_group.agent_auto_scale_group.name
    }
  })

  lifecycle {
    replace_triggered_by = [
      aws_autoscaling_group.agent_auto_scale_group.name
    ]
  }

  depends_on = [aws_iam_role_policy.asg_process_suspender]
}

# Stops all Buildkite agents gracefully during ASG updates/replacements
resource "aws_lambda_function" "stop_buildkite_agents" {
  count = local.enable_graceful_shutdown ? 1 : 0

  function_name = "${local.stack_name_full}-stop-buildkite-agents"
  description   = "Gracefully stops all Buildkite agents in a given Auto Scaling group."
  role          = local.use_custom_stop_buildkite_agents_role ? var.stop_buildkite_agents_role_arn : aws_iam_role.stop_buildkite_agents[0].arn
  handler       = "index.handler"
  runtime       = "python3.12"
  architectures = [var.lambda_architecture]
  timeout       = 60

  filename         = data.archive_file.stop_buildkite_agents[0].output_path
  source_code_hash = data.archive_file.stop_buildkite_agents[0].output_base64sha256

  environment {
    variables = {
      CURRENT_ASG = aws_autoscaling_group.agent_auto_scale_group.name
    }
  }

  tags = local.common_tags
}

data "archive_file" "stop_buildkite_agents" {
  count = local.enable_graceful_shutdown ? 1 : 0

  type        = "zip"
  output_path = "${path.module}/.terraform/lambda/${local.stack_name_full}-stop-buildkite-agents.zip"

  source {
    content  = <<-PYTHON
      import boto3
      import logging
      import json
      import os

      logger = logging.getLogger()
      logger.setLevel(logging.INFO)

      autoscaling_client = boto3.client("autoscaling")
      ssm_client = boto3.client("ssm")

      def handler(event, context):
          logger.info(f"Received event: {json.dumps(event)}")

          if event["tf"]["action"] != "delete":
              return

          # Disabling graceful shutdown and destroying the stack also delete the invocation.
          old_group = event["AutoScalingGroupName"]
          if old_group == os.environ["CURRENT_ASG"]:
              return

          autoscaling_client.update_auto_scaling_group(
              AutoScalingGroupName=old_group,
              MinSize=0,
              DesiredCapacity=0
          )
          stop_bk_agents(old_group)

      def stop_bk_agents(autoscaling_group_name):
          """Gracefully terminates Buildkite agents running in the given Auto Scaling Group."""
          stack_name = autoscaling_group_name.split("-asg")[0]
          commands = ["sudo kill -s SIGTERM $(/bin/pidof buildkite-agent)"]

          logger.info(f"Stopping BK agents in {stack_name}")
          response = ssm_client.send_command(
              Targets=[
                  {
                      "Key": "tag:aws:autoscaling:groupName",
                      "Values": [autoscaling_group_name]
                  }
              ],
              DocumentName="AWS-RunShellScript",
              Comment=f"Stopping BK agents in {stack_name}",
              MaxErrors="100%",
              Parameters={"commands": commands}
          )
          logger.info(f"SSM command response: {response}")
    PYTHON
    filename = "index.py"
  }
}

# A failed update loses the previous input. A failed delete keeps the old group for retry.
resource "aws_lambda_invocation" "stop_buildkite_agents_on_replacement" {
  count = local.enable_graceful_shutdown ? 1 : 0

  function_name   = aws_lambda_function.stop_buildkite_agents[0].function_name
  lifecycle_scope = "CRUD"

  triggers = {
    asg = aws_autoscaling_group.agent_auto_scale_group.name
  }

  lifecycle {
    create_before_destroy = true
  }

  input = jsonencode({
    AutoScalingGroupName = aws_autoscaling_group.agent_auto_scale_group.name
    ManagedLinux         = local.managed_linux
  })

  depends_on = [
    aws_iam_role_policy.stop_buildkite_agents_modify_asg,
    aws_iam_role_policy.stop_buildkite_agents_ssm_document,
    aws_iam_role_policy.stop_buildkite_agents_ssm_instances,
  ]
}
