# Windows Server 2016 (IIS 10 + ASP.NET) 部署指南

本網站已全面改為 **100% 本地自託管架構**（無需 Cloud Run、無需 Firebase、無需安裝 Node.js），可直接放上你公司原本嘅 **Windows Server 2016（IIS 10 + ASP.NET 4.x）**，香港、海外及中國內地訪客均可正常瀏覽。

---

## 一、部署步驟（只需 3 分鐘）

1. **解壓部署檔**
   - 將 `intercontinental-iis-2016.zip` 解壓到你嘅 IIS 網站根目錄（例如 `C:\inetpub\wwwroot\intercontinental\`）。
   - 解壓後目錄內應有以下檔案與資料夾：
     - `index.html`
     - `web.config`
     - `cms_seed.json`
     - `assets/`
     - `legacy/`
     - `api/cms.ashx`
     - `App_Data/`（儲存後台修改後嘅 `cms_data.json` 與自動備份 `.bak`）
     - `uploads/`（儲存後台直接上傳嘅圖片，按年月分資料夾）

2. **修改管理員帳號與密碼（必須）**
   - 用記事本打開根目錄下嘅 `web.config`，修改 `<appSettings>` 內嘅三個數值：
     ```xml
     <appSettings>
       <add key="AdminUsername" value="admin" />
       <add key="AdminPassword" value="請改成你嘅強密碼" />
       <add key="SessionSecret" value="請改成一段隨機長字串" />
     </appSettings>
     ```
   - 儲存 `web.config` 即可立即生效（無需重開伺服器）。

3. **設定資料夾寫入權限（重要！）**
   - 喺 Windows Server 2016 檔案總管中，分別右鍵點擊 **`App_Data`** 同 **`uploads`** 兩個資料夾 → **內容 (Properties) → 安全性 (Security) → 編輯 (Edit)**：
   - 新增或選取 **`IIS_IUSRS`**（若使用自訂應用程式集區，亦可加上 `IIS AppPool\<你的集區名稱>`），勾選 **「修改 (Modify)」** 與 **「寫入 (Write)」** 權限，按確定。

4. **確認 IIS 應用程式集區**
   - 打開 **IIS 管理員 (IIS Manager)**，確認該網站嘅 Application Pool 使用 **.NET CLR Version v4.0**（Windows Server 2016 預設已安裝）。

---

## 二、日常使用與備份

- **登入後台**：打開網站後按右上角 **`[Admin]` / `內容管理`**，輸入 `web.config` 設定嘅帳號密碼即可登入。
- **修改內文與上傳相片**：
  - 支援 **最新消息（連各公司更新年月）**、**關於我們（含 IGHL 5 間公司三欄排版、MCL 14 間戲院）**、**聯絡我們** 獨立逐項增刪及排序。
  - 相片直接上傳至你部伺服器嘅 `uploads/YYYYMM/` 資料夾，單張最大 10MB，每項最多 10 張，支援逐張獨立寬度及排版。
- **備份方式**：只需定期備份 `App_Data/` 同 `uploads/` 兩個資料夾即可完整保留所有修改與上傳圖片；每次儲存亦會自動產生 `App_Data/cms_data.json.bak` 作上一版本備份。
