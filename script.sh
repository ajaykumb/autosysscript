#!/bin/bash
 ########################################################################
 ######
 # Morgan Stanley Autosys Batch Job Script
 # Job Name   : FILE_INGESTION_DAILY
 # Purpose    : Validate and ingest incoming trade files from vendor
 # Owner      : Trade Ops IT BizOps/SRE
 # Exit Codes : 0 = Success, 1 = Failure
 ########################################################################
 ######
 JOB_NAME="FILE_INGESTION_DAILY"
 INCOMING_DIR="/data/incoming/trades"
 ARCHIVE_DIR="/data/archive/trades"
ERROR_DIR="/data/error/trades"
 LOG_DIR="/var/log/autosys/file_ingest"
 SCRIPT_LOG="$LOG_DIR/${JOB_NAME}_$(date +%F).log"
 ALERT_EMAIL="trade-support@ms.com"
 EXPECTED_PATTERN="TRADE_$(date +%Y%m%d).csv"
 mkdir -p $ARCHIVE_DIR $ERROR_DIR $LOG_DIR
 # ==============================
 # Function: Send Alert
 # ==============================
 send_alert() {
    local msg=$1
 echo "[`date`] ALERT: $msg" | tee -a $SCRIPT_LOG
    echo "$msg" | mail -s "Autosys Job Failure: $JOB_NAME" $ALERT_EMAIL
 }
 # ==============================
 # Step 1: Check for incoming file
 # ==============================
 echo "========== Starting Job $JOB_NAME at `date` ==========" >> $SCRIPT_LOG
 FILE="$INCOMING_DIR/$EXPECTED_PATTERN"
 if [ ! -f "$FILE" ]; then
    send_alert "Expected file $EXPECTED_PATTERN not found in $INCOMING_DIR"
    exit 1
 fi
 echo "[`date`] File $EXPECTED_PATTERN found." | tee -a $SCRIPT_LOG
 # ==============================
 # Step 2: Validate file size
 # ==============================
 FILE_SIZE=$(stat -c%s "$FILE")
 if [ $FILE_SIZE -lt 100 ]; then
    send_alert "File $EXPECTED_PATTERN is too small ($FILE_SIZE bytes). Possible corruption."
 mv $FILE $ERROR_DIR/
    exit 1
 fi
 echo "[`date`] File size validation passed: $FILE_SIZE bytes." | tee -a $SCRIPT_LOG
# ==============================
 # Step 3: Load data into DB
 # ==============================
 sqlplus -s trade_user/trade_pass@TRADEDB <<EOF >> $SCRIPT_LOG 2>&1
 WHENEVER SQLERROR EXIT 1
 TRUNCATE TABLE STG_TRADE_LOAD;
 LOAD DATA INFILE '$FILE'
 INTO TABLE STG_TRADE_LOAD
 FIELDS TERMINATED BY ','
 OPTIONALLY ENCLOSED BY '"'
 (TRADE_ID, SYMBOL, QTY, PRICE, TRADE_DATE);
 COMMIT;
 EXIT 0
 EOF
 if [ $? -ne 0 ]; then
    send_alert "SQL Loader failed for $FILE"
 mv $FILE $ERROR_DIR/
    exit 1
 fi
 echo "[`date`] Data loaded successfully into STG_TRADE_LOAD." | tee -a $SCRIPT_LOG
 # ==============================
 # Step 4: Archive file
 # ==============================
 mv $FILE $ARCHIVE_DIR/
 if [ $? -ne 0 ]; then
    send_alert "Failed to archive $FILE"
    exit 1
 fi
 echo "[`date`] File archived to $ARCHIVE_DIR." | tee -a $SCRIPT_LOG
 echo "========== Job Completed Successfully at `date` ==========" >> $SCRIPT_LOG
 exit 
