<%@ Page Language="C#" %>
<%@ Import Namespace="System.Configuration" %>
<!doctype html>
<html lang="en">
<head><meta charset="utf-8"><meta name="az104-release" content="v1"><title>AZ-104 course v1</title></head>
<body>
<h1>AZ-104 learner portal: v1</h1>
<p>Release: v1. The original course home page.</p>
<p id="slot-label"><%= Server.HtmlEncode(ConfigurationManager.AppSettings["LAB_SLOT"] ?? Environment.GetEnvironmentVariable("APPSETTING_LAB_SLOT") ?? "unset") %></p>
<p id="hostname"><%= Server.HtmlEncode(Request.Url.Host) %></p>
<!-- Only the one non-secret teaching setting is shown, never all environment variables. -->
</body>
</html>
