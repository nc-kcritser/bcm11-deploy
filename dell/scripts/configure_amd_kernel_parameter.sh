#!/bin/bash

for i in `cmsh -c "category;list"|grep -v Name|awk -F ' ' '{print $1}'`; do cmsh -c "category;use $i;append kernelparameters "IOMMU=pt";commit"; done
