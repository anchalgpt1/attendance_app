"""One-time import of workers (name + code) from an Excel file into Firestore.

Each row becomes a *partly registered* worker, written exactly as a manager's
Register user without a photo writes one (lib/repository.dart
registerEmployee): an ATTENDANCE_employees doc plus its
ATTENDANCE_employeeCodes/{code} doc. Supervisors then add photos in the app.

Codes are cleaned the way the app cleans them (spaces removed, upper case) and
must use only letters, numbers, - and _. Skipped, with the reason printed:
blank rows, invalid codes, codes repeated in the file, codes already in the
database.

Runs as a preview by default and writes nothing; add --commit to write.

    python tools/import_workers.py workers.xlsx --key service-account.json
    python tools/import_workers.py workers.xlsx --key service-account.json --commit

The key is a Firebase service account file (Project settings -> Service
accounts -> Generate new private key). Keep it out of this folder and never
commit it: it gives full access to the database.
"""

import argparse
import re
import sys
from collections import Counter

import openpyxl

EMPLOYEES = 'ATTENDANCE_employees'
CODES = 'ATTENDANCE_employeeCodes'
CODE_PATTERN = re.compile(r'^[A-Z0-9_-]+$')
RESERVED_ID = re.compile(r'^__.*__$')
# 2 writes per worker; Firestore allows 500 writes per batch.
WORKERS_PER_BATCH = 200


def normalize_code(raw):
    """Same as normalizeCode in lib/models.dart."""
    return re.sub(r'\s+', '', raw).upper()


def is_valid_code(code):
    """Same as isValidCode in lib/models.dart."""
    return bool(CODE_PATTERN.match(code)) and not RESERVED_ID.match(code)


def cell_text(value):
    """Cell value as text; whole numbers lose Excel's trailing .0."""
    if value is None:
        return ''
    if isinstance(value, float) and value.is_integer():
        return str(int(value))
    return str(value).strip()


def column_index(letter):
    return openpyxl.utils.column_index_from_string(letter.upper()) - 1


def find_columns(header, name_col, code_col):
    """Column indexes for name and code: given letters, else from the header."""
    labels = [cell_text(h).lower() for h in header]
    if code_col:
        code_i = column_index(code_col)
    else:
        code_i = next((i for i, h in enumerate(labels) if 'code' in h), None)
    if name_col:
        name_i = column_index(name_col)
    else:
        name_i = next(
            (i for i, h in enumerate(labels) if 'name' in h and i != code_i),
            None,
        )
    if name_i is None or code_i is None:
        sys.exit(
            'Could not find the name and code columns in the first row '
            f'({labels}). Pass them with --name-col and --code-col, e.g. '
            '--name-col A --code-col B.'
        )
    return name_i, code_i


def read_rows(path, sheet, name_col, code_col):
    """[(excel_row_number, name, raw_code)] for every non-header row."""
    wb = openpyxl.load_workbook(path, read_only=True, data_only=True)
    ws = wb[sheet] if sheet else wb.worksheets[0]
    rows = ws.iter_rows(values_only=True)
    header = next(rows, None)
    if header is None:
        sys.exit('The sheet is empty.')
    name_i, code_i = find_columns(header, name_col, code_col)
    out = []
    for n, row in enumerate(rows, start=2):
        name = cell_text(row[name_i]) if name_i < len(row) else ''
        code = cell_text(row[code_i]) if code_i < len(row) else ''
        out.append((n, ' '.join(name.split()), code))
    return out


def plan(rows, existing_codes):
    """Split rows into (to_import [(row, name, code)], skipped [(row, reason)])."""
    counts = Counter(normalize_code(c) for _, _, c in rows if c)
    to_import, skipped = [], []
    for n, name, raw in rows:
        code = normalize_code(raw)
        if not name and not code:
            continue  # blank row
        if not name:
            skipped.append((n, f'no name (code {raw!r})'))
        elif not code:
            skipped.append((n, f'no code ({name})'))
        elif not is_valid_code(code):
            skipped.append(
                (n, f'invalid code {raw!r} ({name}): use only letters, numbers, - and _')
            )
        elif counts[code] > 1:
            skipped.append((n, f'code {code} appears {counts[code]} times in the file ({name})'))
        elif code in existing_codes:
            skipped.append((n, f'code {code} is already registered ({name})'))
        else:
            to_import.append((n, name, code))
    return to_import, skipped


def main():
    p = argparse.ArgumentParser(description=__doc__.split('\n\n')[0])
    p.add_argument('excel', help='the .xlsx file')
    p.add_argument('--key', required=True, help='service account JSON file')
    p.add_argument('--sheet', help='sheet name (default: the first sheet)')
    p.add_argument('--name-col', help='column letter of the name, e.g. A')
    p.add_argument('--code-col', help='column letter of the code, e.g. B')
    p.add_argument('--commit', action='store_true', help='write to Firestore')
    args = p.parse_args()

    from google.cloud import firestore
    from google.oauth2 import service_account

    creds = service_account.Credentials.from_service_account_file(args.key)
    db = firestore.Client(project=creds.project_id, credentials=creds)
    print(f'Project: {creds.project_id}')

    rows = read_rows(args.excel, args.sheet, args.name_col, args.code_col)
    existing = {d.id for d in db.collection(CODES).list_documents()}
    to_import, skipped = plan(rows, existing)

    names = Counter(name.lower() for _, name, _ in to_import)
    print(f'\nWill import {len(to_import)} worker(s):')
    for n, name, code in to_import:
        same = '  (same name as another row)' if names[name.lower()] > 1 else ''
        print(f'  row {n}: {name} · {code}{same}')
    if skipped:
        print(f'\nSkipping {len(skipped)} row(s):')
        for n, reason in skipped:
            print(f'  row {n}: {reason}')

    if not args.commit:
        print('\nPreview only: nothing was written. Re-run with --commit to import.')
        return
    if not to_import:
        print('\nNothing to import.')
        return

    done = 0
    for start in range(0, len(to_import), WORKERS_PER_BATCH):
        batch = db.batch()
        for _, name, code in to_import[start:start + WORKERS_PER_BATCH]:
            ref = db.collection(EMPLOYEES).document()
            batch.create(ref, {
                'name': name,
                'employeeCode': code,
                'faceEmbedding': [],
                'embeddingModel': '',
                'consentGiven': False,
                'createdByUid': 'excel-import',
                'createdByName': 'Excel import',
                'createdAt': firestore.SERVER_TIMESTAMP,
            })
            # create() fails the whole batch if the code was taken meanwhile.
            batch.create(db.collection(CODES).document(code), {
                'employeeId': ref.id,
                'createdAt': firestore.SERVER_TIMESTAMP,
            })
        batch.commit()
        done += min(WORKERS_PER_BATCH, len(to_import) - start)
        print(f'  saved {done}/{len(to_import)}')
    print(f'\nImported {done} worker(s) as partly registered.')


if __name__ == '__main__':
    main()
