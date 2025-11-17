#!/bin/bash
# Supply Chain Security Validation Script
# Validates SBOM, image signing, and SLSA provenance for all deployed images

set -euo pipefail

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

NAMESPACE="${1:-ot-control}"
REPORT_FILE="supply-chain-report-$(date +%Y%m%d-%H%M%S).json"

echo "=================================================="
echo "Supply Chain Security Validation"
echo "Namespace: $NAMESPACE"
echo "=================================================="

# Initialize counters
total_images=0
signed_images=0
unsigned_images=0
sbom_present=0
sbom_missing=0
slsa_compliant=0

declare -a violations=()

# Function to check image signature with cosign
check_image_signature() {
    local image=$1
    if cosign verify --key /etc/cosign/cosign.pub "$image" &>/dev/null; then
        return 0
    else
        return 1
    fi
}

# Function to check SBOM presence
check_sbom() {
    local image=$1
    # Check if SBOM is attached to image
    if cosign verify-attestation --key /etc/cosign/cosign.pub --type cyclonedx "$image" &>/dev/null; then
        return 0
    elif cosign verify-attestation --key /etc/cosign/cosign.pub --type spdx "$image" &>/dev/null; then
        return 0
    else
        return 1
    fi
}

# Function to check SLSA provenance
check_slsa_provenance() {
    local image=$1
    if cosign verify-attestation --key /etc/cosign/cosign.pub --type slsaprovenance "$image" &>/dev/null; then
        return 0
    else
        return 1
    fi
}

# Get all images from pods in namespace
echo -e "\n${YELLOW}[INFO]${NC} Collecting images from namespace: $NAMESPACE"
images=$(kubectl get pods -n "$NAMESPACE" -o jsonpath='{.items[*].spec.containers[*].image}' | tr ' ' '\n' | sort -u)

if [ -z "$images" ]; then
    echo -e "${RED}[ERROR]${NC} No images found in namespace $NAMESPACE"
    exit 1
fi

echo -e "${GREEN}[INFO]${NC} Found $(echo "$images" | wc -l) unique images to validate"
echo ""

# Validate each image
while IFS= read -r image; do
    ((total_images++))
    echo "----------------------------------------"
    echo "Image $total_images: $image"
    
    # Check signature
    echo -n "  Signature verification... "
    if check_image_signature "$image"; then
        echo -e "${GREEN}✓ PASSED${NC}"
        ((signed_images++))
    else
        echo -e "${RED}✗ FAILED${NC}"
        ((unsigned_images++))
        violations+=("UNSIGNED_IMAGE: $image")
    fi
    
    # Check SBOM
    echo -n "  SBOM verification... "
    if check_sbom "$image"; then
        echo -e "${GREEN}✓ PASSED${NC}"
        ((sbom_present++))
    else
        echo -e "${RED}✗ FAILED${NC}"
        ((sbom_missing++))
        violations+=("MISSING_SBOM: $image")
    fi
    
    # Check SLSA provenance
    echo -n "  SLSA provenance... "
    if check_slsa_provenance "$image"; then
        echo -e "${GREEN}✓ PASSED${NC}"
        ((slsa_compliant++))
    else
        echo -e "${YELLOW}⚠ WARNING${NC}"
        violations+=("MISSING_SLSA: $image")
    fi
    
done <<< "$images"

# Calculate percentages
signed_percentage=$(awk "BEGIN {printf \"%.2f\", ($signed_images/$total_images)*100}")
sbom_percentage=$(awk "BEGIN {printf \"%.2f\", ($sbom_present/$total_images)*100}")
slsa_percentage=$(awk "BEGIN {printf \"%.2f\", ($slsa_compliant/$total_images)*100}")

# Generate JSON report
cat > "$REPORT_FILE" <<EOF
{
  "timestamp": "$(date -u +%Y-%m-%dT%H:%M:%SZ)",
  "namespace": "$NAMESPACE",
  "summary": {
    "total_images": $total_images,
    "signed_images": $signed_images,
    "unsigned_images": $unsigned_images,
    "signed_percentage": $signed_percentage,
    "sbom_present": $sbom_present,
    "sbom_missing": $sbom_missing,
    "sbom_percentage": $sbom_percentage,
    "slsa_compliant": $slsa_compliant,
    "slsa_percentage": $slsa_percentage
  },
  "violations": $(printf '%s\n' "${violations[@]}" | jq -R . | jq -s .)
}
EOF

# Print summary
echo ""
echo "=================================================="
echo "                 SUMMARY REPORT"
echo "=================================================="
echo -e "Total Images:        $total_images"
echo -e "Signed Images:       ${GREEN}$signed_images${NC} ($signed_percentage%)"
echo -e "Unsigned Images:     ${RED}$unsigned_images${NC}"
echo -e "SBOM Present:        ${GREEN}$sbom_present${NC} ($sbom_percentage%)"
echo -e "SBOM Missing:        ${RED}$sbom_missing${NC}"
echo -e "SLSA Compliant:      ${GREEN}$slsa_compliant${NC} ($slsa_percentage%)"
echo ""
echo "Report saved to: $REPORT_FILE"

# Export metrics to Prometheus pushgateway
if [ -n "${PROMETHEUS_PUSHGATEWAY:-}" ]; then
    cat <<EOF | curl --data-binary @- "$PROMETHEUS_PUSHGATEWAY/metrics/job/supply_chain_validation/instance/$NAMESPACE"
# HELP supply_chain_signed_images_percentage Percentage of signed container images
# TYPE supply_chain_signed_images_percentage gauge
supply_chain_signed_images_percentage{namespace="$NAMESPACE"} $signed_percentage
# HELP supply_chain_sbom_percentage Percentage of images with SBOM
# TYPE supply_chain_sbom_percentage gauge
supply_chain_sbom_percentage{namespace="$NAMESPACE"} $sbom_percentage
# HELP supply_chain_slsa_percentage Percentage of images with SLSA provenance
# TYPE supply_chain_slsa_percentage gauge
supply_chain_slsa_percentage{namespace="$NAMESPACE"} $slsa_percentage
# HELP supply_chain_unsigned_images_total Total number of unsigned images
# TYPE supply_chain_unsigned_images_total counter
supply_chain_unsigned_images_total{namespace="$NAMESPACE"} $unsigned_images
EOF
    echo -e "${GREEN}[INFO]${NC} Metrics pushed to Prometheus"
fi

# Exit with error if critical violations found
if [ $unsigned_images -gt 0 ]; then
    echo -e "\n${RED}[CRITICAL]${NC} Unsigned images detected in namespace $NAMESPACE"
    echo "This violates security policy. Immediate action required."
    exit 1
fi

if [ $sbom_missing -gt 0 ]; then
    echo -e "\n${YELLOW}[WARNING]${NC} Images without SBOM detected"
fi

echo -e "\n${GREEN}[SUCCESS]${NC} Supply chain validation completed"
exit 0
