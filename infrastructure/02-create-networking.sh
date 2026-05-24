#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/config.sh"

echo "========================================="
echo " Step 2: Creating VPC and Networking"
echo "========================================="

# Create VPC
echo "Creating VPC..."
VPC_ID=$(aws ec2 create-vpc \
    --cidr-block "$VPC_CIDR" \
    --tag-specifications "ResourceType=vpc,Tags=[{Key=Name,Value=${PROJECT_NAME}-vpc},{Key=Project,Value=${PROJECT_NAME}}]" \
    --region "$AWS_REGION" \
    --query 'Vpc.VpcId' --output text)
echo "  VPC created: $VPC_ID"

# Enable DNS
aws ec2 modify-vpc-attribute --vpc-id "$VPC_ID" --enable-dns-support '{"Value":true}' --region "$AWS_REGION"
aws ec2 modify-vpc-attribute --vpc-id "$VPC_ID" --enable-dns-hostnames '{"Value":true}' --region "$AWS_REGION"

# Create Internet Gateway
echo "Creating Internet Gateway..."
IGW_ID=$(aws ec2 create-internet-gateway \
    --tag-specifications "ResourceType=internet-gateway,Tags=[{Key=Name,Value=${PROJECT_NAME}-igw},{Key=Project,Value=${PROJECT_NAME}}]" \
    --region "$AWS_REGION" \
    --query 'InternetGateway.InternetGatewayId' --output text)
aws ec2 attach-internet-gateway --internet-gateway-id "$IGW_ID" --vpc-id "$VPC_ID" --region "$AWS_REGION"
echo "  Internet Gateway: $IGW_ID"

# Get availability zones
AZ1=$(aws ec2 describe-availability-zones --region "$AWS_REGION" --query 'AvailabilityZones[0].ZoneName' --output text)
AZ2=$(aws ec2 describe-availability-zones --region "$AWS_REGION" --query 'AvailabilityZones[1].ZoneName' --output text)

# Create Public Subnets
echo "Creating subnets..."
PUBLIC_SUBNET_1=$(aws ec2 create-subnet \
    --vpc-id "$VPC_ID" --cidr-block "$PUBLIC_SUBNET_1_CIDR" --availability-zone "$AZ1" \
    --tag-specifications "ResourceType=subnet,Tags=[{Key=Name,Value=${PROJECT_NAME}-public-1},{Key=Project,Value=${PROJECT_NAME}}]" \
    --region "$AWS_REGION" --query 'Subnet.SubnetId' --output text)

PUBLIC_SUBNET_2=$(aws ec2 create-subnet \
    --vpc-id "$VPC_ID" --cidr-block "$PUBLIC_SUBNET_2_CIDR" --availability-zone "$AZ2" \
    --tag-specifications "ResourceType=subnet,Tags=[{Key=Name,Value=${PROJECT_NAME}-public-2},{Key=Project,Value=${PROJECT_NAME}}]" \
    --region "$AWS_REGION" --query 'Subnet.SubnetId' --output text)

# Create Private Subnets
PRIVATE_SUBNET_1=$(aws ec2 create-subnet \
    --vpc-id "$VPC_ID" --cidr-block "$PRIVATE_SUBNET_1_CIDR" --availability-zone "$AZ1" \
    --tag-specifications "ResourceType=subnet,Tags=[{Key=Name,Value=${PROJECT_NAME}-private-1},{Key=Project,Value=${PROJECT_NAME}}]" \
    --region "$AWS_REGION" --query 'Subnet.SubnetId' --output text)

PRIVATE_SUBNET_2=$(aws ec2 create-subnet \
    --vpc-id "$VPC_ID" --cidr-block "$PRIVATE_SUBNET_2_CIDR" --availability-zone "$AZ2" \
    --tag-specifications "ResourceType=subnet,Tags=[{Key=Name,Value=${PROJECT_NAME}-private-2},{Key=Project,Value=${PROJECT_NAME}}]" \
    --region "$AWS_REGION" --query 'Subnet.SubnetId' --output text)

echo "  Public Subnets:  $PUBLIC_SUBNET_1, $PUBLIC_SUBNET_2"
echo "  Private Subnets: $PRIVATE_SUBNET_1, $PRIVATE_SUBNET_2"

# Enable auto-assign public IPs on public subnets
aws ec2 modify-subnet-attribute --subnet-id "$PUBLIC_SUBNET_1" --map-public-ip-on-launch --region "$AWS_REGION"
aws ec2 modify-subnet-attribute --subnet-id "$PUBLIC_SUBNET_2" --map-public-ip-on-launch --region "$AWS_REGION"

# Create public route table
echo "Creating route tables..."
PUBLIC_RT=$(aws ec2 create-route-table \
    --vpc-id "$VPC_ID" \
    --tag-specifications "ResourceType=route-table,Tags=[{Key=Name,Value=${PROJECT_NAME}-public-rt},{Key=Project,Value=${PROJECT_NAME}}]" \
    --region "$AWS_REGION" --query 'RouteTable.RouteTableId' --output text)

aws ec2 create-route --route-table-id "$PUBLIC_RT" --destination-cidr-block 0.0.0.0/0 --gateway-id "$IGW_ID" --region "$AWS_REGION" > /dev/null
aws ec2 associate-route-table --route-table-id "$PUBLIC_RT" --subnet-id "$PUBLIC_SUBNET_1" --region "$AWS_REGION" > /dev/null
aws ec2 associate-route-table --route-table-id "$PUBLIC_RT" --subnet-id "$PUBLIC_SUBNET_2" --region "$AWS_REGION" > /dev/null

# Create NAT Gateway for private subnets (so Fargate tasks can pull images & reach internet)
echo "Creating NAT Gateway (this may take a couple of minutes)..."
EIP_ALLOC=$(aws ec2 allocate-address --domain vpc --region "$AWS_REGION" --query 'AllocationId' --output text)
NAT_GW=$(aws ec2 create-nat-gateway \
    --subnet-id "$PUBLIC_SUBNET_1" --allocation-id "$EIP_ALLOC" \
    --tag-specifications "ResourceType=natgateway,Tags=[{Key=Name,Value=${PROJECT_NAME}-natgw},{Key=Project,Value=${PROJECT_NAME}}]" \
    --region "$AWS_REGION" --query 'NatGateway.NatGatewayId' --output text)
echo "  NAT Gateway: $NAT_GW (waiting for it to become available...)"
aws ec2 wait nat-gateway-available --nat-gateway-ids "$NAT_GW" --region "$AWS_REGION"
echo "  NAT Gateway is available."

# Create private route table
PRIVATE_RT=$(aws ec2 create-route-table \
    --vpc-id "$VPC_ID" \
    --tag-specifications "ResourceType=route-table,Tags=[{Key=Name,Value=${PROJECT_NAME}-private-rt},{Key=Project,Value=${PROJECT_NAME}}]" \
    --region "$AWS_REGION" --query 'RouteTable.RouteTableId' --output text)

aws ec2 create-route --route-table-id "$PRIVATE_RT" --destination-cidr-block 0.0.0.0/0 --nat-gateway-id "$NAT_GW" --region "$AWS_REGION" > /dev/null
aws ec2 associate-route-table --route-table-id "$PRIVATE_RT" --subnet-id "$PRIVATE_SUBNET_1" --region "$AWS_REGION" > /dev/null
aws ec2 associate-route-table --route-table-id "$PRIVATE_RT" --subnet-id "$PRIVATE_SUBNET_2" --region "$AWS_REGION" > /dev/null

# Save outputs for other scripts
cat > "$SCRIPT_DIR/networking-outputs.env" <<EOF
VPC_ID=$VPC_ID
PUBLIC_SUBNET_1=$PUBLIC_SUBNET_1
PUBLIC_SUBNET_2=$PUBLIC_SUBNET_2
PRIVATE_SUBNET_1=$PRIVATE_SUBNET_1
PRIVATE_SUBNET_2=$PRIVATE_SUBNET_2
IGW_ID=$IGW_ID
NAT_GW=$NAT_GW
EIP_ALLOC=$EIP_ALLOC
PUBLIC_RT=$PUBLIC_RT
PRIVATE_RT=$PRIVATE_RT
EOF

echo ""
echo "Networking outputs saved to: $SCRIPT_DIR/networking-outputs.env"
echo "Step 2 complete."
