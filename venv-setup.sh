#!/bin/bash

# Alma 9 default Python is 3.9.x
python -m venv venv
source venv/bin/activate

pip install -r requirements.txt
