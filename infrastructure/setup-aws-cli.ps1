# Full AWS infrastructure setup via AWS CLI (ap-south-1)
# Run from repo root: .\infrastructure\setup-aws-cli.ps1
# Requires: AWS CLI configured (aws configure), config.sh vars

$ErrorActionPreference = "Stop"
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$ProjectRoot = Split-Path -Parent $ScriptDir

# Load config (same as config.sh)
$AWS_REGION = "ap-south-1"
$PROJECT_NAME = "chatgpt-clone"
$ENVIRONMENT = "production"
$BACKEND_ECR_REPO = "${PROJECT_NAME}-backend"
$FRONTEND_ECR_REPO = "${PROJECT_NAME}-frontend"
$GRAFANA_ECR_REPO = "${PROJECT_NAME}-grafana"
$ECS_CLUSTER_NAME = "${PROJECT_NAME}-cluster"
$BACKEND_SERVICE_NAME = "${PROJECT_NAME}-backend-service"
$FRONTEND_SERVICE_NAME = "${PROJECT_NAME}-frontend-service"
$BACKEND_TASK_FAMILY = "${PROJECT_NAME}-backend-task"
$FRONTEND_TASK_FAMILY = "${PROJECT_NAME}-frontend-task"
$BACKEND_CPU = "512"
$BACKEND_MEMORY = "1024"
$FRONTEND_CPU = "256"
$FRONTEND_MEMORY = "512"
$REDIS_CLUSTER_ID = "${PROJECT_NAME}-redis"
$REDIS_NODE_TYPE = "cache.t3.micro"
$REDIS_NUM_CACHE_NODES = "1"
$ALB_NAME = "${PROJECT_NAME}-alb"
$BACKEND_TG_NAME = "${PROJECT_NAME}-backend-tg"
$FRONTEND_TG_NAME = "${PROJECT_NAME}-frontend-tg"
$VPC_CIDR = "10.0.0.0/16"
$PUBLIC_SUBNET_1_CIDR = "10.0.1.0/24"
$PUBLIC_SUBNET_2_CIDR = "10.0.2.0/24"
$PRIVATE_SUBNET_1_CIDR = "10.0.3.0/24"
$PRIVATE_SUBNET_2_CIDR = "10.0.4.0/24"
$OPENAI_API_KEY = if ($env:OPENAI_API_KEY) { $env:OPENAI_API_KEY } else { "sk-your-key" }
$MONGODB_URI = if ($env:MONGODB_URI) { $env:MONGODB_URI } else { "mongodb+srv://user:pass@cluster.mongodb.net/chatapp" }
$MONGODB_DB_NAME = "chatapp"
$GRAFANA_ADMIN_USER = if ($env:GRAFANA_ADMIN_USER) { $env:GRAFANA_ADMIN_USER } else { "admin" }
$GRAFANA_ADMIN_PASSWORD = if ($env:GRAFANA_ADMIN_PASSWORD) { $env:GRAFANA_ADMIN_PASSWORD } else { "admin" }

function Write-EnvFile {
    param([string]$Path, [hashtable]$Vars)
    $lines = $Vars.GetEnumerator() | ForEach-Object { "$($_.Key)=$($_.Value)" }
    Set-Content -Path $Path -Value $lines
}

function Get-EnvFile {
    param([string]$Path)
    $h = @{}
    if (Test-Path $Path) {
        Get-Content $Path | ForEach-Object {
            if ($_ -match '^([^=]+)=(.*)$') { $h[$matches[1]] = $matches[2] }
        }
    }
    return $h
}

Write-Host "============================================"
Write-Host " Full AWS Setup - ap-south-1"
Write-Host "============================================"

# --- Step 2: VPC & Networking ---
Write-Host "`nStep 2: Creating VPC and networking..."
$vpc = aws ec2 create-vpc --cidr-block $VPC_CIDR --tag-specifications "ResourceType=vpc,Tags=[{Key=Name,Value=${PROJECT_NAME}-vpc},{Key=Project,Value=${PROJECT_NAME}}]" --region $AWS_REGION | ConvertFrom-Json
$VPC_ID = $vpc.Vpc.VpcId
aws ec2 modify-vpc-attribute --vpc-id $VPC_ID --enable-dns-support '{"Value":true}' --region $AWS_REGION | Out-Null
aws ec2 modify-vpc-attribute --vpc-id $VPC_ID --enable-dns-hostnames '{"Value":true}' --region $AWS_REGION | Out-Null

$igw = aws ec2 create-internet-gateway --tag-specifications "ResourceType=internet-gateway,Tags=[{Key=Name,Value=${PROJECT_NAME}-igw},{Key=Project,Value=${PROJECT_NAME}}]" --region $AWS_REGION | ConvertFrom-Json
$IGW_ID = $igw.InternetGateway.InternetGatewayId
aws ec2 attach-internet-gateway --internet-gateway-id $IGW_ID --vpc-id $VPC_ID --region $AWS_REGION | Out-Null

$azs = (aws ec2 describe-availability-zones --region $AWS_REGION --query 'AvailabilityZones[*].ZoneName' --output json | ConvertFrom-Json)
$AZ1 = $azs[0]; $AZ2 = $azs[1]

$sn1 = aws ec2 create-subnet --vpc-id $VPC_ID --cidr-block $PUBLIC_SUBNET_1_CIDR --availability-zone $AZ1 --tag-specifications "ResourceType=subnet,Tags=[{Key=Name,Value=${PROJECT_NAME}-public-1}]" --region $AWS_REGION | ConvertFrom-Json
$sn2 = aws ec2 create-subnet --vpc-id $VPC_ID --cidr-block $PUBLIC_SUBNET_2_CIDR --availability-zone $AZ2 --tag-specifications "ResourceType=subnet,Tags=[{Key=Name,Value=${PROJECT_NAME}-public-2}]" --region $AWS_REGION | ConvertFrom-Json
$sn3 = aws ec2 create-subnet --vpc-id $VPC_ID --cidr-block $PRIVATE_SUBNET_1_CIDR --availability-zone $AZ1 --tag-specifications "ResourceType=subnet,Tags=[{Key=Name,Value=${PROJECT_NAME}-private-1}]" --region $AWS_REGION | ConvertFrom-Json
$sn4 = aws ec2 create-subnet --vpc-id $VPC_ID --cidr-block $PRIVATE_SUBNET_2_CIDR --availability-zone $AZ2 --tag-specifications "ResourceType=subnet,Tags=[{Key=Name,Value=${PROJECT_NAME}-private-2}]" --region $AWS_REGION | ConvertFrom-Json
$PUBLIC_SUBNET_1 = $sn1.Subnet.SubnetId; $PUBLIC_SUBNET_2 = $sn2.Subnet.SubnetId
$PRIVATE_SUBNET_1 = $sn3.Subnet.SubnetId; $PRIVATE_SUBNET_2 = $sn4.Subnet.SubnetId
aws ec2 modify-subnet-attribute --subnet-id $PUBLIC_SUBNET_1 --map-public-ip-on-launch --region $AWS_REGION | Out-Null
aws ec2 modify-subnet-attribute --subnet-id $PUBLIC_SUBNET_2 --map-public-ip-on-launch --region $AWS_REGION | Out-Null

$rtPub = aws ec2 create-route-table --vpc-id $VPC_ID --tag-specifications "ResourceType=route-table,Tags=[{Key=Name,Value=${PROJECT_NAME}-public-rt}]" --region $AWS_REGION | ConvertFrom-Json
$PUBLIC_RT = $rtPub.RouteTable.RouteTableId
aws ec2 create-route --route-table-id $PUBLIC_RT --destination-cidr-block 0.0.0.0/0 --gateway-id $IGW_ID --region $AWS_REGION | Out-Null
aws ec2 associate-route-table --route-table-id $PUBLIC_RT --subnet-id $PUBLIC_SUBNET_1 --region $AWS_REGION | Out-Null
aws ec2 associate-route-table --route-table-id $PUBLIC_RT --subnet-id $PUBLIC_SUBNET_2 --region $AWS_REGION | Out-Null

Write-Host "  Creating NAT Gateway (waiting ~2 min)..."
$eip = aws ec2 allocate-address --domain vpc --region $AWS_REGION | ConvertFrom-Json
$EIP_ALLOC = $eip.AllocationId
$nat = aws ec2 create-nat-gateway --subnet-id $PUBLIC_SUBNET_1 --allocation-id $EIP_ALLOC --tag-specifications "ResourceType=natgateway,Tags=[{Key=Name,Value=${PROJECT_NAME}-natgw}]" --region $AWS_REGION | ConvertFrom-Json
$NAT_GW = $nat.NatGateway.NatGatewayId
aws ec2 wait nat-gateway-available --nat-gateway-ids $NAT_GW --region $AWS_REGION

$rtPriv = aws ec2 create-route-table --vpc-id $VPC_ID --tag-specifications "ResourceType=route-table,Tags=[{Key=Name,Value=${PROJECT_NAME}-private-rt}]" --region $AWS_REGION | ConvertFrom-Json
$PRIVATE_RT = $rtPriv.RouteTable.RouteTableId
aws ec2 create-route --route-table-id $PRIVATE_RT --destination-cidr-block 0.0.0.0/0 --nat-gateway-id $NAT_GW --region $AWS_REGION | Out-Null
aws ec2 associate-route-table --route-table-id $PRIVATE_RT --subnet-id $PRIVATE_SUBNET_1 --region $AWS_REGION | Out-Null
aws ec2 associate-route-table --route-table-id $PRIVATE_RT --subnet-id $PRIVATE_SUBNET_2 --region $AWS_REGION | Out-Null

Write-EnvFile -Path "$ScriptDir\networking-outputs.env" -Vars @{
    VPC_ID = $VPC_ID; PUBLIC_SUBNET_1 = $PUBLIC_SUBNET_1; PUBLIC_SUBNET_2 = $PUBLIC_SUBNET_2
    PRIVATE_SUBNET_1 = $PRIVATE_SUBNET_1; PRIVATE_SUBNET_2 = $PRIVATE_SUBNET_2
    IGW_ID = $IGW_ID; NAT_GW = $NAT_GW; EIP_ALLOC = $EIP_ALLOC; PUBLIC_RT = $PUBLIC_RT; PRIVATE_RT = $PRIVATE_RT
}
Write-Host "  Networking complete."

# --- Step 3: Security Groups ---
Write-Host "`nStep 3: Creating security groups..."
$albSg = aws ec2 create-security-group --group-name "${PROJECT_NAME}-alb-sg" --description "ALB SG" --vpc-id $VPC_ID --region $AWS_REGION | ConvertFrom-Json
$ALB_SG = $albSg.GroupId
aws ec2 authorize-security-group-ingress --group-id $ALB_SG --protocol tcp --port 80 --cidr 0.0.0.0/0 --region $AWS_REGION | Out-Null
aws ec2 authorize-security-group-ingress --group-id $ALB_SG --protocol tcp --port 443 --cidr 0.0.0.0/0 --region $AWS_REGION | Out-Null

$ecsSg = aws ec2 create-security-group --group-name "${PROJECT_NAME}-ecs-sg" --description "ECS tasks SG" --vpc-id $VPC_ID --region $AWS_REGION | ConvertFrom-Json
$ECS_SG = $ecsSg.GroupId
aws ec2 authorize-security-group-ingress --group-id $ECS_SG --protocol tcp --port 8000 --source-group $ALB_SG --region $AWS_REGION | Out-Null
aws ec2 authorize-security-group-ingress --group-id $ECS_SG --protocol tcp --port 3000 --source-group $ALB_SG --region $AWS_REGION | Out-Null

$redisSg = aws ec2 create-security-group --group-name "${PROJECT_NAME}-redis-sg" --description "Redis SG" --vpc-id $VPC_ID --region $AWS_REGION | ConvertFrom-Json
$REDIS_SG = $redisSg.GroupId
aws ec2 authorize-security-group-ingress --group-id $REDIS_SG --protocol tcp --port 6379 --source-group $ECS_SG --region $AWS_REGION | Out-Null

Write-EnvFile -Path "$ScriptDir\security-groups-outputs.env" -Vars @{ ALB_SG = $ALB_SG; ECS_SG = $ECS_SG; REDIS_SG = $REDIS_SG }
Write-Host "  Security groups complete."

# --- Step 4: ElastiCache Redis ---
Write-Host "`nStep 4: Creating ElastiCache Redis (waiting a few min)..."
aws elasticache create-cache-subnet-group --cache-subnet-group-name "${PROJECT_NAME}-redis-subnet" --cache-subnet-group-description "Redis subnet" --subnet-ids $PRIVATE_SUBNET_1 $PRIVATE_SUBNET_2 --region $AWS_REGION 2>$null
aws elasticache create-cache-cluster --cache-cluster-id $REDIS_CLUSTER_ID --cache-node-type $REDIS_NODE_TYPE --engine redis --engine-version "7.1" --num-cache-nodes $REDIS_NUM_CACHE_NODES --cache-subnet-group-name "${PROJECT_NAME}-redis-subnet" --security-group-ids $REDIS_SG --region $AWS_REGION --tags Key=Name,Value="${PROJECT_NAME}-redis" 2>$null
aws elasticache wait cache-cluster-available --cache-cluster-id $REDIS_CLUSTER_ID --region $AWS_REGION
$redisDesc = aws elasticache describe-cache-clusters --cache-cluster-id $REDIS_CLUSTER_ID --show-cache-node-info --region $AWS_REGION | ConvertFrom-Json
$REDIS_ENDPOINT = $redisDesc.CacheClusters[0].CacheNodes[0].Endpoint.Address
$REDIS_PORT = $redisDesc.CacheClusters[0].CacheNodes[0].Endpoint.Port
$REDIS_URL = "redis://${REDIS_ENDPOINT}:${REDIS_PORT}"
Write-EnvFile -Path "$ScriptDir\elasticache-outputs.env" -Vars @{ REDIS_ENDPOINT = $REDIS_ENDPOINT; REDIS_PORT = $REDIS_PORT; REDIS_URL = $REDIS_URL }
Write-Host "  Redis: $REDIS_ENDPOINT`:$REDIS_PORT"

# --- Step 5: ALB ---
Write-Host "`nStep 5: Creating ALB and target groups..."
$lb = aws elbv2 create-load-balancer --name $ALB_NAME --subnets $PUBLIC_SUBNET_1 $PUBLIC_SUBNET_2 --security-groups $ALB_SG --scheme internet-facing --type application --region $AWS_REGION --tags Key=Name,Value="${PROJECT_NAME}-alb" | ConvertFrom-Json
$ALB_ARN = $lb.LoadBalancers[0].LoadBalancerArn
$ALB_DNS = (aws elbv2 describe-load-balancers --load-balancer-arns $ALB_ARN --region $AWS_REGION | ConvertFrom-Json).LoadBalancers[0].DNSName

$btg = aws elbv2 create-target-group --name $BACKEND_TG_NAME --protocol HTTP --port 8000 --vpc-id $VPC_ID --target-type ip --health-check-path "/api/health" --health-check-interval-seconds 30 --region $AWS_REGION | ConvertFrom-Json
$BACKEND_TG_ARN = $btg.TargetGroups[0].TargetGroupArn
$ftg = aws elbv2 create-target-group --name $FRONTEND_TG_NAME --protocol HTTP --port 3000 --vpc-id $VPC_ID --target-type ip --health-check-path "/" --health-check-interval-seconds 30 --region $AWS_REGION | ConvertFrom-Json
$FRONTEND_TG_ARN = $ftg.TargetGroups[0].TargetGroupArn

$list = aws elbv2 create-listener --load-balancer-arn $ALB_ARN --protocol HTTP --port 80 --default-actions Type=forward,TargetGroupArn=$FRONTEND_TG_ARN --region $AWS_REGION | ConvertFrom-Json
$LISTENER_ARN = $list.Listeners[0].ListenerArn
aws elbv2 create-rule --listener-arn $LISTENER_ARN --priority 10 --conditions Field=path-pattern,Values='/api/*' --actions Type=forward,TargetGroupArn=$BACKEND_TG_ARN --region $AWS_REGION | Out-Null

Write-EnvFile -Path "$ScriptDir\alb-outputs.env" -Vars @{ ALB_ARN = $ALB_ARN; ALB_DNS = $ALB_DNS; BACKEND_TG_ARN = $BACKEND_TG_ARN; FRONTEND_TG_ARN = $FRONTEND_TG_ARN; LISTENER_ARN = $LISTENER_ARN }
Write-Host "  ALB DNS: $ALB_DNS"

# --- Step 6: ECS Cluster, IAM, Task Defs, Services ---
Write-Host "`nStep 6: Creating ECS cluster and services..."
$AWS_ACCOUNT_ID = (aws sts get-caller-identity --query Account --output text)
$BACKEND_IMAGE = "${AWS_ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com/${BACKEND_ECR_REPO}:latest"
$FRONTEND_IMAGE = "${AWS_ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com/${FRONTEND_ECR_REPO}:latest"

aws ecs create-cluster --cluster-name $ECS_CLUSTER_NAME --capacity-providers FARGATE --default-capacity-provider-strategy capacityProvider=FARGATE,weight=1 --settings name=containerInsights,value=enabled --region $AWS_REGION --tags key=Name,value="${PROJECT_NAME}-cluster" | Out-Null

$trustPolicy = '{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Principal":{"Service":"ecs-tasks.amazonaws.com"},"Action":"sts:AssumeRole"}]}'
$EXEC_ROLE_NAME = "${PROJECT_NAME}-ecs-execution-role"
try { aws iam get-role --role-name $EXEC_ROLE_NAME 2>$null } catch {
    aws iam create-role --role-name $EXEC_ROLE_NAME --assume-role-policy-document $trustPolicy | Out-Null
    aws iam attach-role-policy --role-name $EXEC_ROLE_NAME --policy-arn arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy | Out-Null
}
$EXEC_ROLE_ARN = "arn:aws:iam::${AWS_ACCOUNT_ID}:role/${EXEC_ROLE_NAME}"

$TASK_ROLE_NAME = "${PROJECT_NAME}-backend-task-role"
$taskPolicy = '{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Action":["cloudwatch:PutMetricData","logs:CreateLogStream","logs:PutLogEvents","logs:DescribeLogStreams"],"Resource":"*"}]}'
try { aws iam get-role --role-name $TASK_ROLE_NAME 2>$null } catch {
    aws iam create-role --role-name $TASK_ROLE_NAME --assume-role-policy-document $trustPolicy | Out-Null
    aws iam put-role-policy --role-name $TASK_ROLE_NAME --policy-name CloudWatchMetricsWrite --policy-document $taskPolicy | Out-Null
}
$TASK_ROLE_ARN = "arn:aws:iam::${AWS_ACCOUNT_ID}:role/${TASK_ROLE_NAME}"

aws logs create-log-group --log-group-name "/ecs/${PROJECT_NAME}/backend" --region $AWS_REGION 2>$null
aws logs create-log-group --log-group-name "/ecs/${PROJECT_NAME}/frontend" --region $AWS_REGION 2>$null

$backendTaskDef = @"
{
  "family": "$BACKEND_TASK_FAMILY",
  "networkMode": "awsvpc",
  "requiresCompatibilities": ["FARGATE"],
  "cpu": "$BACKEND_CPU",
  "memory": "$BACKEND_MEMORY",
  "executionRoleArn": "$EXEC_ROLE_ARN",
  "taskRoleArn": "$TASK_ROLE_ARN",
  "containerDefinitions": [{
    "name": "backend",
    "image": "$BACKEND_IMAGE",
    "essential": true,
    "portMappings": [{"containerPort": 8000, "protocol": "tcp"}],
    "environment": [
      {"name": "OPENAI_API_KEY", "value": "$OPENAI_API_KEY"},
      {"name": "MONGODB_URI", "value": "$MONGODB_URI"},
      {"name": "MONGODB_DB_NAME", "value": "$MONGODB_DB_NAME"},
      {"name": "REDIS_URL", "value": "$REDIS_URL"},
      {"name": "ALLOWED_ORIGINS", "value": "http://$ALB_DNS"},
      {"name": "UPLOAD_DIR", "value": "uploads"},
      {"name": "AWS_REGION", "value": "$AWS_REGION"},
      {"name": "ENVIRONMENT", "value": "$ENVIRONMENT"},
      {"name": "LOG_LEVEL", "value": "INFO"}
    ],
    "logConfiguration": {"logDriver": "awslogs","options": {"awslogs-group": "/ecs/${PROJECT_NAME}/backend","awslogs-region": "$AWS_REGION","awslogs-stream-prefix": "backend"}}
  }]
}
"@
$backendTaskDef | Out-File -FilePath "$ScriptDir\backend-td.json" -Encoding utf8 -NoNewline
aws ecs register-task-definition --cli-input-json "file://$($ScriptDir.Replace('\','/'))/backend-td.json" --region $AWS_REGION | Out-Null

$frontendTaskDef = @"
{
  "family": "$FRONTEND_TASK_FAMILY",
  "networkMode": "awsvpc",
  "requiresCompatibilities": ["FARGATE"],
  "cpu": "$FRONTEND_CPU",
  "memory": "$FRONTEND_MEMORY",
  "executionRoleArn": "$EXEC_ROLE_ARN",
  "containerDefinitions": [{
    "name": "frontend",
    "image": "$FRONTEND_IMAGE",
    "essential": true,
    "portMappings": [{"containerPort": 3000, "protocol": "tcp"}],
    "environment": [{"name": "NEXT_PUBLIC_API_URL", "value": "http://$ALB_DNS"}],
    "logConfiguration": {"logDriver": "awslogs","options": {"awslogs-group": "/ecs/${PROJECT_NAME}/frontend","awslogs-region": "$AWS_REGION","awslogs-stream-prefix": "frontend"}}
  }]
}
"@
$frontendTaskDef | Out-File -FilePath "$ScriptDir\frontend-td.json" -Encoding utf8 -NoNewline
aws ecs register-task-definition --cli-input-json "file://$($ScriptDir.Replace('\','/'))/frontend-td.json" --region $AWS_REGION | Out-Null

$netConfig = "awsvpcConfiguration={subnets=[$PRIVATE_SUBNET_1,$PRIVATE_SUBNET_2],securityGroups=[$ECS_SG],assignPublicIp=DISABLED}"
aws ecs create-service --cluster $ECS_CLUSTER_NAME --service-name $BACKEND_SERVICE_NAME --task-definition $BACKEND_TASK_FAMILY --desired-count 1 --launch-type FARGATE --network-configuration $netConfig --load-balancers "targetGroupArn=$BACKEND_TG_ARN,containerName=backend,containerPort=8000" --region $AWS_REGION | Out-Null
aws ecs create-service --cluster $ECS_CLUSTER_NAME --service-name $FRONTEND_SERVICE_NAME --task-definition $FRONTEND_TASK_FAMILY --desired-count 1 --launch-type FARGATE --network-configuration $netConfig --load-balancers "targetGroupArn=$FRONTEND_TG_ARN,containerName=frontend,containerPort=3000" --region $AWS_REGION | Out-Null

Write-EnvFile -Path "$ScriptDir\ecs-outputs.env" -Vars @{
    ECS_CLUSTER_NAME = $ECS_CLUSTER_NAME; BACKEND_SERVICE_NAME = $BACKEND_SERVICE_NAME; FRONTEND_SERVICE_NAME = $FRONTEND_SERVICE_NAME
    EXEC_ROLE_ARN = $EXEC_ROLE_ARN; TASK_ROLE_ARN = $TASK_ROLE_ARN; BACKEND_IMAGE = $BACKEND_IMAGE; FRONTEND_IMAGE = $FRONTEND_IMAGE
}
Write-Host "  ECS cluster and services created."

# --- Step 10: Grafana ---
Write-Host "`nStep 10: Deploying Grafana..."
$GRAFANA_SERVICE_NAME = "${PROJECT_NAME}-grafana-service"
$GRAFANA_TASK_FAMILY = "${PROJECT_NAME}-grafana-task"
$GRAFANA_IMAGE = "${AWS_ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com/${GRAFANA_ECR_REPO}:latest"

$grafanaSg = aws ec2 create-security-group --group-name "${PROJECT_NAME}-grafana-sg" --description "Grafana SG" --vpc-id $VPC_ID --region $AWS_REGION | ConvertFrom-Json
$GRAFANA_SG = $grafanaSg.GroupId
aws ec2 authorize-security-group-ingress --group-id $GRAFANA_SG --protocol tcp --port 3001 --source-group $ALB_SG --region $AWS_REGION | Out-Null

$grafanaTg = aws elbv2 create-target-group --name "${PROJECT_NAME}-grafana-tg" --protocol HTTP --port 3001 --vpc-id $VPC_ID --target-type ip --health-check-path "/api/health" --health-check-interval-seconds 30 --region $AWS_REGION | ConvertFrom-Json
$GRAFANA_TG_ARN = $grafanaTg.TargetGroups[0].TargetGroupArn
aws elbv2 create-rule --listener-arn $LISTENER_ARN --priority 5 --conditions Field=path-pattern,Values='/grafana*' --actions Type=forward,TargetGroupArn=$GRAFANA_TG_ARN --region $AWS_REGION | Out-Null

$GRAFANA_TASK_ROLE = "${PROJECT_NAME}-grafana-task-role"
$grafanaPolicy = '{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Action":["cloudwatch:DescribeAlarmsForMetric","cloudwatch:DescribeAlarmHistory","cloudwatch:DescribeAlarms","cloudwatch:ListMetrics","cloudwatch:GetMetricData","cloudwatch:GetMetricStatistics","logs:DescribeLogGroups","logs:GetLogGroupFields","logs:StartQuery","logs:StopQuery","logs:GetQueryResults","logs:GetLogEvents","logs:FilterLogEvents","ec2:DescribeTags","ec2:DescribeInstances","ec2:DescribeRegions","tag:GetResources","ecs:ListClusters","ecs:ListServices","ecs:DescribeServices"],"Resource":"*"}]}'
try { aws iam get-role --role-name $GRAFANA_TASK_ROLE 2>$null } catch {
    aws iam create-role --role-name $GRAFANA_TASK_ROLE --assume-role-policy-document $trustPolicy | Out-Null
    aws iam put-role-policy --role-name $GRAFANA_TASK_ROLE --policy-name CloudWatchReadAccess --policy-document $grafanaPolicy | Out-Null
}
$GRAFANA_TASK_ROLE_ARN = "arn:aws:iam::${AWS_ACCOUNT_ID}:role/${GRAFANA_TASK_ROLE}"

aws logs create-log-group --log-group-name "/ecs/${PROJECT_NAME}/grafana" --region $AWS_REGION 2>$null

$grafanaTaskDef = @"
{
  "family": "$GRAFANA_TASK_FAMILY",
  "networkMode": "awsvpc",
  "requiresCompatibilities": ["FARGATE"],
  "cpu": "256",
  "memory": "512",
  "executionRoleArn": "$EXEC_ROLE_ARN",
  "taskRoleArn": "$GRAFANA_TASK_ROLE_ARN",
  "containerDefinitions": [{
    "name": "grafana",
    "image": "$GRAFANA_IMAGE",
    "essential": true,
    "portMappings": [{"containerPort": 3001, "protocol": "tcp"}],
    "environment": [
      {"name": "GF_SERVER_HTTP_PORT", "value": "3001"},
      {"name": "GF_SERVER_ROOT_URL", "value": "http://$ALB_DNS/grafana"},
      {"name": "GF_SERVER_SERVE_FROM_SUB_PATH", "value": "true"},
      {"name": "GF_SECURITY_ADMIN_USER", "value": "$GRAFANA_ADMIN_USER"},
      {"name": "GF_SECURITY_ADMIN_PASSWORD", "value": "$GRAFANA_ADMIN_PASSWORD"},
      {"name": "AWS_REGION", "value": "$AWS_REGION"}
    ],
    "logConfiguration": {"logDriver": "awslogs","options": {"awslogs-group": "/ecs/${PROJECT_NAME}/grafana","awslogs-region": "$AWS_REGION","awslogs-stream-prefix": "grafana"}}
  }]
}
"@
$grafanaTaskDef | Out-File -FilePath "$ScriptDir\grafana-td.json" -Encoding utf8 -NoNewline
aws ecs register-task-definition --cli-input-json "file://$($ScriptDir.Replace('\','/'))/grafana-td.json" --region $AWS_REGION | Out-Null

$grafanaNetConfig = "awsvpcConfiguration={subnets=[$PRIVATE_SUBNET_1,$PRIVATE_SUBNET_2],securityGroups=[$GRAFANA_SG],assignPublicIp=DISABLED}"
aws ecs create-service --cluster $ECS_CLUSTER_NAME --service-name $GRAFANA_SERVICE_NAME --task-definition $GRAFANA_TASK_FAMILY --desired-count 1 --launch-type FARGATE --network-configuration $grafanaNetConfig --load-balancers "targetGroupArn=$GRAFANA_TG_ARN,containerName=grafana,containerPort=3001" --region $AWS_REGION | Out-Null

Write-EnvFile -Path "$ScriptDir\grafana-outputs.env" -Vars @{ GRAFANA_ECR_REPO = $GRAFANA_ECR_REPO; GRAFANA_IMAGE = $GRAFANA_IMAGE; GRAFANA_SERVICE_NAME = $GRAFANA_SERVICE_NAME; GRAFANA_SG = $GRAFANA_SG; GRAFANA_TG_ARN = $GRAFANA_TG_ARN }
foreach ($f in @("backend-td.json","frontend-td.json","grafana-td.json")) { if (Test-Path "$ScriptDir\$f") { Remove-Item "$ScriptDir\$f" -Force } }

Write-Host ""
Write-Host "============================================"
Write-Host " SETUP COMPLETE"
Write-Host "============================================"
Write-Host " Application URL:  http://$ALB_DNS"
Write-Host " Grafana:          http://$ALB_DNS/grafana  (admin / $GRAFANA_ADMIN_PASSWORD)"
Write-Host " Region:           $AWS_REGION"
Write-Host ""
Write-Host " Push images via GitHub Actions or run:"
Write-Host "   aws ecr get-login-password --region $AWS_REGION | docker login --username AWS --password-stdin $AWS_ACCOUNT_ID.dkr.ecr.$AWS_REGION.amazonaws.com"
Write-Host "   docker build -t $BACKEND_ECR_REPO:latest .\backend; docker tag ... ; docker push ..."
Write-Host " Then force new deployment: aws ecs update-service --cluster $ECS_CLUSTER_NAME --service $BACKEND_SERVICE_NAME --force-new-deployment --region $AWS_REGION"
