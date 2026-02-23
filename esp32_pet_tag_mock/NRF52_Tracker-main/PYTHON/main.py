import asyncio
import struct
import datetime
from bleak import BleakClient, BleakScanner

# ==========================================
# ⚙️ CONFIGURATION
# ==========================================
TARGET_ADDRESS = "DF:EA:77:0D:2E:12"
DAILY_UUID = "a9261b36-07ea-f5b7-8846-e1363e48b5be"
ADAPTER = "hci1"
EXPECTED_SIZE = 52  # ขนาดข้อมูลต่อ 1 วัน (บีบอัดแล้ว)

# บัฟเฟอร์รวมสำหรับการรับข้อมูล
data_buffer = bytearray()

def process_package(package):
    """ฟังก์ชันถอดรหัสข้อมูล 52 Bytes"""
    try:
        y, m, d = struct.unpack('<HBB', package[:4])
        print(f"\n{'-'*20} 🗓️ ข้อมูลวันที่: {d:02d}/{m:02d}/{y} {'-'*20}")
        print(f"{'เวลา':<8} | {'นอน %':<8} | {'เดิน %':<8} | {'วิ่ง %':<8} | {'พลิกตัว'}")
        
        offset = 4
        for h in range(24):
            packed, = struct.unpack('<H', package[offset:offset+2])
            
            # Unpacking bits
            sleep_pct = (packed >> 9) & 0x7F
            walk_pct  = (packed >> 2) & 0x7F
            turn_over = packed & 0x03
            run_pct   = 100 - (sleep_pct + walk_pct)
            if run_pct < 0: run_pct = 0

            if (sleep_pct + walk_pct + run_pct) > 0:
                print(f"{h:02d}:00    | {sleep_pct:>5}%   | {walk_pct:>5}%   | {run_pct:>5}%   | {turn_over:>5}")
            offset += 2
        print(f"{'='*60}")
        
        # บันทึกลงไฟล์เพื่อกันลืม
        with open("pet_history_log.csv", "a") as f:
            f.write(f"{y}-{m}-{d}, Received at {datetime.datetime.now()}\n")
            
    except Exception as e:
        print(f"⚠️ ผิดพลาดในการถอดรหัสชุดข้อมูล: {e}")

def handle_daily_report(sender, data):
    global data_buffer
    # นำข้อมูลที่ได้รับมาต่อท้ายบัฟเฟอร์
    data_buffer.extend(data)
    
    # วนลูปตรวจสอบว่าในบัฟเฟอร์มีข้อมูลครบ 52 bytes หรือยัง (เผื่อส่งมาพร้อมกันหลายชุด)
    while len(data_buffer) >= EXPECTED_SIZE:
        # ดึง 52 bytes แรกออกมาประมวลผล
        current_package = data_buffer[:EXPECTED_SIZE]
        process_package(current_package)
        
        # ตัดข้อมูลที่ประมวลผลแล้วออกจากบัฟเฟอร์
        data_buffer = data_buffer[EXPECTED_SIZE:]
        print(f"✅ ประมวลผลสำเร็จ 1 ชุด, เหลือข้อมูลในบัฟเฟอร์ {len(data_buffer)} bytes")

async def main():
    print(f"🔍 กำลังเชื่อมต่อกับ: {TARGET_ADDRESS} ...")
    
    # เพิ่มการ Retry กรณีเชื่อมต่อหลุด
    while True:
        try:
            async with BleakClient(TARGET_ADDRESS, adapter=ADAPTER) as client:
                if client.is_connected:
                    print(f"✅ เชื่อมต่อสำเร็จ! [{datetime.datetime.now().strftime('%H:%M:%S')}]")
                    
                    # เริ่มรับ Notification
                    await client.start_notify(DAILY_UUID, handle_daily_report)
                    
                    # ตรวจเช็คสถานะการเชื่อมต่อตลอดเวลา
                    while client.is_connected:
                        await asyncio.sleep(1)
                else:
                    print("❌ ไม่สามารถเชื่อมต่อได้, กำลังลองใหม่...")
        
        except Exception as e:
            print(f"⚠️ การเชื่อมต่อขัดข้อง: {e}")
            print("🔄 กำลังพยายามเชื่อมต่อใหม่ใน 5 วินาที...")
            await asyncio.sleep(5)

if __name__ == "__main__":
    try:
        asyncio.run(main())
    except KeyboardInterrupt:
        print("\n👋 ปิดโปรแกรม")