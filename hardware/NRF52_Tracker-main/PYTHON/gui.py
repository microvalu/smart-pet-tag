import sqlite3
import pandas as pd
import matplotlib.pyplot as plt

# ==========================================
# ⚙️ CONFIGURATION
# ==========================================
DB_NAME = "pet_tracker.db"
TARGET_DATE = "2026-02-06" 

def analyze_pet_data(date):
    try:
        conn = sqlite3.connect(DB_NAME)
        query = f"SELECT * FROM activity_logs WHERE date = '{date}'"
        df = pd.read_sql_query(query, conn)
        conn.close()

        if df.empty:
            print(f"❌ ไม่พบข้อมูลสำหรับวันที่ {date}")
            return

        # จัดการข้อมูลซ้ำและเรียงลำดับตามชั่วโมง
        df = df.sort_values('hour').drop_duplicates('hour', keep='last')
        
        # มั่นใจว่ามีครบทุกชั่วโมง (ถ้าชั่วโมงไหนขาดให้เป็น 0)
        df = df.set_index('hour').reindex(range(24), fill_value=0).reset_index()

        avg_activities = df[['sleep_pct', 'walk_pct', 'run_pct']].mean()
        
        print(f"📊 สรุปกิจกรรมวันที่ {date}")
        print(avg_activities)
        
        create_charts(df, avg_activities, date)

    except Exception as e:
        print(f"⚠️ เกิดข้อผิดพลาด: {e}")

def create_charts(df, avg_series, date):
    plt.rcParams['font.family'] = 'sans-serif'
    fig, (ax1, ax2) = plt.subplots(1, 2, figsize=(16, 7))

    # --- กราฟที่ 1: กราฟวงกลม (เหมือนเดิม) ---
    labels = ['Sleep', 'Walk', 'Run']
    colors = ['#ff9999','#66b3ff','#99ff99']
    ax1.pie(avg_series, labels=labels, autopct='%1.1f%%', startangle=140, 
            colors=colors, explode=(0.05, 0, 0), shadow=True)
    ax1.set_title(f"Overall Activity Pattern: {date}", fontsize=14)

    # --- กราฟที่ 2: กราฟสไตล์หุ้น (Stacked Area Chart) ---
    # ใช้สีแบบ Gradient/Semi-transparent
    pal = ['#ff9999', '#66b3ff', '#99ff99']
    
    # ถมสีพื้นที่ใต้กราฟแบบซ้อนกัน
    ax2.stackplot(df['hour'], df['sleep_pct'], df['walk_pct'], df['run_pct'], 
                  labels=labels, colors=pal, alpha=0.7)

    # เพิ่มเส้นขอบด้านบนของแต่ละพื้นที่ให้ดูคมชัดเหมือนกราฟหุ้น
    ax2.plot(df['hour'], df['sleep_pct'], color='#d65f5f', lw=1.5, alpha=0.8)
    ax2.plot(df['hour'], df['sleep_pct'] + df['walk_pct'], color='#4a90e2', lw=1.5, alpha=0.8)

    # ตกแต่งรายละเอียด
    ax2.set_title(f"Hourly Activity Trend (Area Chart): {date}", fontsize=14)
    ax2.set_xlabel("Hour of Day (0-23)", fontsize=12)
    ax2.set_ylabel("Accumulated Percentage (%)", fontsize=12)
    ax2.set_xlim(0, 23)
    ax2.set_ylim(0, 100)
    ax2.set_xticks(range(0, 24))
    ax2.grid(True, linestyle=':', alpha=0.5)
    ax2.legend(loc='upper left', frameon=True)

    plt.tight_layout()
    plt.show()

if __name__ == "__main__":
    analyze_pet_data(TARGET_DATE)