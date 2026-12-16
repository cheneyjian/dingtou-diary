"""Compare v1 exports without exposing journal contents in diagnostics."""

import argparse
import json
import re
from datetime import datetime
from pathlib import Path
from uuid import UUID
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError


FIELDS = ('id', 'category', 'occurredAt', 'timeZoneID', 'note', 'durationMinutes',
          'createdAt', 'updatedAt')
STAMP = re.compile(r'[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}\.[0-9]{3}Z')


def load(path):
    data = json.loads(path.read_text(encoding='utf-8'))
    if (not isinstance(data, dict) or type(data.get('schemaVersion')) is not int
            or data['schemaVersion'] != 1 or not isinstance(data.get('entries'), list)):
        raise ValueError('invalid backup envelope or unsupported version')
    entries = {}
    for index, entry in enumerate(data['entries']):
        try:
            if (not isinstance(entry, dict) or 'workout' in entry or 'reading' in entry
                    or not all(key in entry for key in FIELDS)):
                raise ValueError
            uid = entry['id']
            if not isinstance(uid, str) or str(UUID(uid)) != uid:
                raise ValueError
            if entry['category'] not in ('reading', 'exercise', 'investment', 'friends', 'family'):
                raise ValueError
            if not isinstance(entry['note'], str):
                raise ValueError
            minutes = entry['durationMinutes']
            if minutes is not None and not (type(minutes) is int and 0 < minutes <= 2147483647):
                raise ValueError
            ZoneInfo(entry['timeZoneID'])
            for key in ('occurredAt', 'createdAt', 'updatedAt'):
                if not STAMP.fullmatch(entry[key]):
                    raise ValueError
                datetime.strptime(entry[key], '%Y-%m-%dT%H:%M:%S.%fZ')
            row = tuple(entry[k] for k in FIELDS)
            if uid in entries and entries[uid] != row:
                raise ValueError
            entries[uid] = row
        except (AttributeError, TypeError, ValueError, ZoneInfoNotFoundError):
            raise ValueError(f'invalid or conflicting entry at index {index}') from None
    return entries


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('expected', type=Path)
    parser.add_argument('exports', nargs='+', type=Path)
    args = parser.parse_args()
    try:
        expected = load(args.expected)
        for export in args.exports:
            if load(export) != expected:
                raise ValueError(f'{export.name}: record count or fields differ')
            print(f'{export.name}: {len(expected)} matching records')
    except (OSError, ValueError) as error:
        parser.exit(1, f'Failed: {error}\n')
