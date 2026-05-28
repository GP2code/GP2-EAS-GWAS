#!/bin/bash

set -euo pipefail

############################################
# GP2 EAS genotype QC and plink preparation
############################################

cut -f1-6 ~/chr1_EAS_release11_vwb.psam > chr1_samples.tsv
awk '$4==1 || $4==2 {print $1 "\t" $2}' chr1_samples.tsv > samples_to_keep.txt

PLINK_PREFIX="~/workspace/gp2_tier2_eu_release11/imputed_genotypes/EAS"
KEEP_FILE="samples_to_keep.txt"

############################################
# 1. Subset each chromosome
############################################

for i in {1..22}; do
  plink2 \
    --pfile ${PLINK_PREFIX}/chr${i}_EAS_release11_vwb \
    --keep ${KEEP_FILE} \
    --make-pgen \
    --out chr${i}_EAS_subset
done

############################################
# 2. Convert each chromosome to BED format
############################################

for i in {1..22}; do
  plink2 \
    --pfile ${PLINK_PREFIX}/chr${i}_EAS_release11_vwb \
    --keep ${KEEP_FILE} \
    --make-bed \
    --out chr${i}_EAS_subset
done

############################################
# 3. Count variants before filtering
############################################

for f in chr*_EAS_subset.bim; do
  chr=$(echo "$f" | cut -d'_' -f1)
  count=$(wc -l < "$f")
  echo -e "${chr}\t${count}"
done | sort -V > variant_counts_per_chr_before_filtering.txt

############################################
# 4. Merge chromosomes
# sorted_merge.txt should contain chr2–chr22 prefixes
############################################

ls ~/workspace/gp2_tier2_eu_release11/imputed_genotypes/EAS/chr*_EAS_release11_vwb.pgen | sed 's/\.pgen//' > merge_list.txt

plink \
  --bfile chr1_EAS_subset \
  --merge-list sorted_merge.txt \
  --make-bed \
  --out EAS_all_chromosomes

plink2 \
  --bfile EAS_all_chromosomes \
  --make-pgen \
  --out EAS_all_chromosomes

############################################
# 5. Remove SNPs with call rate <95%
############################################

plink2 \
  --pfile EAS_all_chromosomes \
  --geno 0.05 \
  --make-pgen \
  --out step1_geno95

for i in {1..22}; do
  awk -v chr=$i '$1==chr {c++} END {print "chr"chr, c+0}' step1_geno95.pvar
done > variant_counts_after_geno95.txt

############################################
# 6. Remove samples with call rate <95%
############################################

plink2 \
  --pfile step1_geno95 \
  --mind 0.05 \
  --make-pgen \
  --out step2_mind95

############################################
# 7. Heterozygosity check
############################################

plink2 \
  --pfile step2_mind95 \
  --het \
  --out step3_heterozygosity

awk 'NR>1 && ($6 < -0.15 || $6 > 0.15) {print $1, $2}' \
  step3_heterozygosity.het > fail_het.txt

plink2 \
  --pfile step2_mind95 \
  --remove fail_het.txt \
  --make-pgen \
  --out step3_no_het_outliers

############################################
# 8. Hardy-Weinberg equilibrium filter
############################################

plink2 \
  --pfile step3_no_het_outliers \
  --hwe 1e-4 \
  --make-pgen \
  --out step4_hwe_filtered

############################################
# 9. Relatedness filtering using KING
############################################

plink2 \
  --pfile step4_hwe_filtered \
  --make-king-table \
  --out step5_king

plink2 \
  --pfile step4_hwe_filtered \
  --king-cutoff 0.0884 \
  --make-pgen \
  --out step5_unrelated
  

############################################
# 10. Prepare PCA variants: MAF >= 0.01
############################################

plink2 \
  --pfile step5_unrelated \
  --maf 0.01 \
  --make-pgen \
  --out step_pca_maf01

############################################
# 11. LD pruning for PCA
############################################

plink2 \
  --pfile step_pca_maf01 \
  --indep-pairwise 200 50 0.2 \
  --out step_pca_pruned

############################################
# 12. PCA
############################################

plink2 \
  --pfile step_pca_maf01 \
  --extract step_pca_pruned.prune.in \
  --pca 20 \
  --out step_pca

############################################
# 13. Final filtered genotype for association
############################################

plink2 \
  --pfile step5_unrelated \
  --make-bed \
  --out eas_final_filtered_unrelated

awk 'NR>1 {print $1, $2}' step5_unrelated.psam > sample_list.txt

for i in {1..22}; do
  awk -v chr=$i '$1==chr {c++} END {print "chr"chr, c+0}' \
    eas_final_filtered_unrelated.bim
done > filtered_variants.txt


############################################
# 14. PLINK2 association analysis
############################################

mkdir -p ./result_eas

plink2 \
  --bfile ./data/eas_final_filtered_unrelated \
  --maf 0.01 \
  --mac 20 \
  --glm hide-covar no-x-sex firth-fallback cols=+a1freq,+a1freqcc,+a1count,+totallele,+a1countcc,+totallelecc,+err \
  --covar ./data/new_covariates.txt \
  --covar-name SEX,PC1-PC10 \
  --out ./result_eas/eas_plink_asso_new

  
  
