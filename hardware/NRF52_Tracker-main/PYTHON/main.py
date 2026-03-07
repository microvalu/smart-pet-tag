"""
PET-TRACKER-ROM BLE Gateway — receives 7-byte HourRecords
and sends a timestamp ACK to clear the tag's flash.

Protocol:
  Tag sends N x 7-byte HourRecords via notify on DATA_UUID,
  followed by an end marker (year == 0).
  Gateway replies with 7-byte timestamp on TIME_UUID to ACK.
"""

import asyncio
import struct
import datetime
from bleak import BleakClient, BleakScanner

# ==========================================
# CONFIGURATION
# ==========================================
TARGET_NAME    = "PET-TRACKER-ROM"
DATA_UUID      = "a9261b36-07ea-f5b7-8846-e1363e48b5be"
TIME_UUID      = "e2a895f0-c1b1-4a2e-8a5e-2b6e6b6b7b8b"
SYNC_CMD       = bytes([0x01])
RECORD_SIZE    = 7

records = []
sync_done = asyncio.Event()


def unpack_record(data: bytes):
    """Decode a 7-byte HourRecord."""
    year, month, day, hour, packed = struct.unpack('<HBBBH', data)
    sleep_pct = (packed >> 9) & 0x7F
    walk_pct  = (packed >> 2) & 0x7F
    turns     = packed & 0x03
    run_pct   = max(0, 100 - sleep_pct - walk_pct)
    return {
        'year': year, 'month': month, 'day': day, 'hour': hour,
        'sleep': sleep_pct, 'walk': walk_pct, 'run': run_pct, 'turns': turns
    }


def on_data_notify(sender, data: bytearray):
    """Handle incoming HourRecord notifications."""
    if len(data) < RECORD_SIZE:
        return

    offset = 0
    while offset + RECORD_SIZE <= len(data):
        chunk = data[offset:offset + RECORD_SIZE]
        rec = unpack_record(chunk)

        if rec['year'] == 0:
            sync_done.set()
            return

        records.append(rec)
        print(f"  {rec['year']:04d}-{rec['month']:02d}-{rec['day']:02d} "
              f"{rec['hour']:02d}:00  "
              f"S={rec['sleep']:>3d}%  W={rec['walk']:>3d}%  "
              f"R={rec['run']:>3d}%  T={rec['turns']}")
        offset += RECORD_SIZE


def build_time_ack() -> bytes:
    """Pack current local time into 7-byte timestamp for the tag."""
    now = datetime.datetime.now()
    return struct.pack('<HBBBBB',
                       now.year, now.month, now.day,
                       now.hour, now.minute, now.second)


async def find_device():
    """Scan for the pet tracker by name."""
    print(f"Scanning for '{TARGET_NAME}'...")
    devices = await BleakScanner.discover(timeout=10.0)
    for d in devices:
        if d.name and TARGET_NAME in d.name:
            print(f"Found: {d.name} [{d.address}]")
            return d.address
    return None


async def sync_once(address: str):
    """Connect, request sync, receive records, ACK."""
    global records
    records = []
    sync_done.clear()

    async with BleakClient(address) as client:
        if not client.is_connected:
            print("Connection failed")
            return

        print(f"Connected [{datetime.datetime.now().strftime('%H:%M:%S')}]")

        await client.start_notify(DATA_UUID, on_data_notify)

        print("Requesting sync...")
        await client.write_gatt_char(TIME_UUID, SYNC_CMD)

        try:
            await asyncio.wait_for(sync_done.wait(), timeout=30.0)
        except asyncio.TimeoutError:
            print("Sync timed out after 30 s")
            return

        print(f"\nReceived {len(records)} record(s)")

        if records:
            ack = build_time_ack()
            await client.write_gatt_char(TIME_UUID, ack)
            print("ACK sent, tag memory cleared")

            with open("pet_history_log.csv", "a") as f:
                for r in records:
                    f.write(f"{r['year']}-{r['month']:02d}-{r['day']:02d},"
                            f"{r['hour']:02d}:00,"
                            f"{r['sleep']},{r['walk']},{r['run']},{r['turns']}\n")
            print(f"Saved to pet_history_log.csv")


async def main():
    while True:
        address = await find_device()
        if address:
            try:
                await sync_once(address)
            except Exception as e:
                print(f"Error: {e}")
        else:
            print("Device not found")

        print("Next scan in 60 s...\n")
        await asyncio.sleep(60)


if __name__ == "__main__":
    try:
        asyncio.run(main())
    except KeyboardInterrupt:
        print("\nStopped")
