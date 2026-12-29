<%@ WebHandler Language="C#" Class="CmsHandler" %>

using System;
using System.Configuration;
using System.IO;
using System.Security.Cryptography;
using System.Text;
using System.Web;
using System.Web.Script.Serialization;

public class CmsHandler : IHttpHandler
{
    private const string COOKIE_NAME = "ighl_cms_session";
    private static readonly object FileLock = new object();
    private static readonly string[] AllowedExts = { ".jpg", ".jpeg", ".png", ".gif", ".webp" };

    public bool IsReusable { get { return false; } }

    public void ProcessRequest(HttpContext context)
    {
        context.Response.ContentType = "application/json; charset=utf-8";
        context.Response.Cache.SetCacheability(HttpCacheability.NoCache);
        context.Response.Cache.SetNoStore();

        string action = (context.Request.QueryString["action"] ?? "").Trim().ToLowerInvariant();
        string method = context.Request.HttpMethod.ToUpperInvariant();

        try
        {
            if (action == "load" && method == "GET")
            {
                HandleLoad(context);
            }
            else if (action == "me" && method == "GET")
            {
                HandleMe(context);
            }
            else if (action == "login" && method == "POST")
            {
                HandleLogin(context);
            }
            else if (action == "logout" && method == "POST")
            {
                HandleLogout(context);
            }
            else if (action == "save" && method == "POST")
            {
                HandleSave(context);
            }
            else if (action == "upload" && method == "POST")
            {
                HandleUpload(context);
            }
            else
            {
                WriteError(context, 400, "Invalid action or HTTP method.");
            }
        }
        catch (Exception ex)
        {
            WriteError(context, 500, "Server error: " + ex.Message);
        }
    }

    private void HandleLoad(HttpContext context)
    {
        string dataPath = GetDataFilePath(context);
        string seedPath = context.Server.MapPath("~/cms_seed.json");

        lock (FileLock)
        {
            if (!File.Exists(dataPath))
            {
                string dir = Path.GetDirectoryName(dataPath);
                if (!Directory.Exists(dir)) Directory.CreateDirectory(dir);
                if (File.Exists(seedPath))
                {
                    File.Copy(seedPath, dataPath, false);
                }
                else
                {
                    File.WriteAllText(dataPath, "{\"news\":[],\"aboutBlocks\":[],\"contacts\":[]}", Encoding.UTF8);
                }
            }
            string json = File.ReadAllText(dataPath, Encoding.UTF8);
            context.Response.StatusCode = 200;
            context.Response.Write(json);
        }
    }

    private void HandleMe(HttpContext context)
    {
        string user = GetAuthenticatedUser(context);
        WriteJson(context, 200, new
        {
            authenticated = !string.IsNullOrEmpty(user),
            username = user ?? ""
        });
    }

    private void HandleLogin(HttpContext context)
    {
        string body = ReadBody(context);
        var js = new JavaScriptSerializer();
        var payload = js.Deserialize<System.Collections.Generic.Dictionary<string, object>>(body);
        if (payload == null)
        {
            WriteError(context, 400, "Invalid JSON payload.");
            return;
        }

        string username = payload.ContainsKey("username") && payload["username"] != null ? payload["username"].ToString().Trim() : "";
        string password = payload.ContainsKey("password") && payload["password"] != null ? payload["password"].ToString() : "";

        string expectedUser = ConfigurationManager.AppSettings["AdminUsername"] ?? "admin";
        string expectedPass = ConfigurationManager.AppSettings["AdminPassword"] ?? "";

        if (string.IsNullOrEmpty(expectedPass))
        {
            WriteError(context, 500, "AdminPassword is not configured in web.config.");
            return;
        }

        if (!FixedTimeEquals(username, expectedUser) || !FixedTimeEquals(password, expectedPass))
        {
            WriteError(context, 401, "帳號或密碼不正確。");
            return;
        }

        string token = CreateSessionToken(username);
        var cookie = new HttpCookie(COOKIE_NAME, token)
        {
            HttpOnly = true,
            Secure = context.Request.IsSecureConnection,
            Path = "/",
            Expires = DateTime.UtcNow.AddHours(12)
        };
        context.Response.Cookies.Add(cookie);

        WriteJson(context, 200, new { ok = true, username = username });
    }

    private void HandleLogout(HttpContext context)
    {
        var cookie = new HttpCookie(COOKIE_NAME, "")
        {
            HttpOnly = true,
            Path = "/",
            Expires = DateTime.UtcNow.AddDays(-1)
        };
        context.Response.Cookies.Add(cookie);
        WriteJson(context, 200, new { ok = true });
    }

    private void HandleSave(HttpContext context)
    {
        string user = GetAuthenticatedUser(context);
        if (string.IsNullOrEmpty(user))
        {
            WriteError(context, 401, "請先登入管理員帳號。");
            return;
        }

        string body = ReadBody(context);
        if (string.IsNullOrWhiteSpace(body))
        {
            WriteError(context, 400, "Empty payload.");
            return;
        }

        // Validate JSON syntax before saving
        var js = new JavaScriptSerializer { MaxJsonLength = 20 * 1024 * 1024 };
        var parsed = js.DeserializeObject(body);
        if (parsed == null)
        {
            WriteError(context, 400, "Invalid JSON format.");
            return;
        }

        string dataPath = GetDataFilePath(context);
        string backupPath = dataPath + ".bak";
        string tmpPath = dataPath + ".tmp";

        lock (FileLock)
        {
            string dir = Path.GetDirectoryName(dataPath);
            if (!Directory.Exists(dir)) Directory.CreateDirectory(dir);
            if (File.Exists(dataPath))
            {
                File.Copy(dataPath, backupPath, true);
            }
            File.WriteAllText(tmpPath, body, new UTF8Encoding(false));
            if (File.Exists(dataPath)) File.Delete(dataPath);
            File.Move(tmpPath, dataPath);
        }

        WriteJson(context, 200, new { ok = true, savedAt = DateTime.UtcNow.ToString("o") });
    }

    private void HandleUpload(HttpContext context)
    {
        string user = GetAuthenticatedUser(context);
        if (string.IsNullOrEmpty(user))
        {
            WriteError(context, 401, "請先登入管理員帳號。");
            return;
        }

        if (context.Request.Files.Count == 0)
        {
            WriteError(context, 400, "未收到上傳的圖片檔案。");
            return;
        }

        HttpPostedFile file = context.Request.Files[0];
        if (file == null || file.ContentLength <= 0)
        {
            WriteError(context, 400, "圖片檔案為空。");
            return;
        }
        if (file.ContentLength > 10 * 1024 * 1024)
        {
            WriteError(context, 400, "單張圖片不可超過 10MB。");
            return;
        }

        string ext = (Path.GetExtension(file.FileName) ?? "").ToLowerInvariant();
        if (Array.IndexOf(AllowedExts, ext) < 0)
        {
            WriteError(context, 400, "僅支援 JPG / PNG / GIF / WebP 圖片格式。");
            return;
        }

        string subFolder = DateTime.UtcNow.ToString("yyyyMM");
        string uploadsRoot = context.Server.MapPath("~/uploads/" + subFolder);
        if (!Directory.Exists(uploadsRoot))
        {
            Directory.CreateDirectory(uploadsRoot);
        }

        string fileName = Guid.NewGuid().ToString("N") + ext;
        string savePath = Path.Combine(uploadsRoot, fileName);
        file.SaveAs(savePath);

        string webUrl = "./uploads/" + subFolder + "/" + fileName;
        WriteJson(context, 200, new { ok = true, url = webUrl });
    }

    private string GetDataFilePath(HttpContext context)
    {
        return context.Server.MapPath("~/App_Data/cms_data.json");
    }

    private string ReadBody(HttpContext context)
    {
        context.Request.InputStream.Position = 0;
        using (var reader = new StreamReader(context.Request.InputStream, Encoding.UTF8))
        {
            return reader.ReadToEnd();
        }
    }

    private string GetSessionSecret()
    {
        string s = ConfigurationManager.AppSettings["SessionSecret"];
        if (!string.IsNullOrEmpty(s)) return s;
        return "CHANGE_THIS_SECRET_IN_WEB_CONFIG_2026";
    }

    private string CreateSessionToken(string username)
    {
        long exp = DateTimeOffset.UtcNow.AddHours(12).ToUnixTimeSeconds();
        string payload = username + "|" + exp.ToString();
        string sig = ComputeHmac(payload, GetSessionSecret());
        return Convert.ToBase64String(Encoding.UTF8.GetBytes(payload + "|" + sig));
    }

    private string GetAuthenticatedUser(HttpContext context)
    {
        HttpCookie cookie = context.Request.Cookies[COOKIE_NAME];
        if (cookie == null || string.IsNullOrEmpty(cookie.Value)) return null;
        try
        {
            string decoded = Encoding.UTF8.GetString(Convert.FromBase64String(cookie.Value));
            string[] parts = decoded.Split('|');
            if (parts.Length != 3) return null;
            string username = parts[0];
            long exp;
            if (!long.TryParse(parts[1], out exp)) return null;
            if (DateTimeOffset.UtcNow.ToUnixTimeSeconds() > exp) return null;
            string expectedSig = ComputeHmac(parts[0] + "|" + parts[1], GetSessionSecret());
            if (!FixedTimeEquals(parts[2], expectedSig)) return null;
            return username;
        }
        catch
        {
            return null;
        }
    }

    private static string ComputeHmac(string data, string secret)
    {
        using (var hmac = new HMACSHA256(Encoding.UTF8.GetBytes(secret)))
        {
            byte[] hash = hmac.ComputeHash(Encoding.UTF8.GetBytes(data));
            return Convert.ToBase64String(hash);
        }
    }

    private static bool FixedTimeEquals(string a, string b)
    {
        if (a == null || b == null) return false;
        byte[] ba = Encoding.UTF8.GetBytes(a);
        byte[] bb = Encoding.UTF8.GetBytes(b);
        int diff = ba.Length ^ bb.Length;
        int len = Math.Min(ba.Length, bb.Length);
        for (int i = 0; i < len; i++) diff |= ba[i] ^ bb[i];
        return diff == 0;
    }

    private static void WriteJson(HttpContext context, int statusCode, object obj)
    {
        var js = new JavaScriptSerializer();
        context.Response.StatusCode = statusCode;
        context.Response.Write(js.Serialize(obj));
    }

    private static void WriteError(HttpContext context, int statusCode, string message)
    {
        WriteJson(context, statusCode, new { ok = false, error = message });
    }
}
