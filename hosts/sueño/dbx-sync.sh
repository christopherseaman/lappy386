#! /bin/bash
SOURCE_DIR="/Users/christopher/Library/CloudStorage/Dropbox/"
TARGET_DIR="/Volumes/share/dbx"

if [ -d "$SOURCE_DIR" ] && [ -d "$TARGET_DIR" ]; then
  echo "Starting sync from $SOURCE_DIR to $TARGET_DIR..."
  rclone copy "$SOURCE_DIR" "$TARGET_DIR" \
    --transfers 8 \
    --progress \
    --exclude '.venv/' \
    --exclude 'node_modules/'
  echo "Sync completed."
else
  echo "Error: Source or target directory does not exist."
fi

# rclone copy /Users/christopher/Library/CloudStorage/Dropbox/ /Volumes/share/dbx \
#   --transfers 8 \
#   --progress \
#   --exclude '.venv/' \
#   --exclude 'node_modules/'
