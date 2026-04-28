# Database Population README

This guide explains how to populate the PostgreSQL database using `psql`.

## Why this method is used

We use the `psql` terminal and `\copy` commands to populate the database because pgAdmin does not have direct access to local files on our system. This makes it difficult to import CSV files through the graphical interface.Because of this limitation, we use the command-line approach, which allows us to directly reference and load files from our local machine without permission or path issues.

## Prerequisites

- PostgreSQL installed  
- A database already created  
- Tables already created  
- The `dml.sql` file  
- CSV files stored locally  

## Steps

### 1. Open a terminal
- Windows: Command Prompt or PowerShell  
- macOS/Linux: Terminal  

### 2. Connect to PostgreSQL
psql -U postgres -d yourdatabasename

### 3. Populate the database
- Open `dml.sql`
- Update file paths
- Copy each `\copy` statement
- Run them one by one in `psql`

### 4. Exit
\q
