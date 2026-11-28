<%@ Page Language="C#" %>
<%@ Import Namespace="System.Configuration" %>
<!doctype html>
<html lang="en">
<head><meta charset="utf-8"><meta name="az104-release" content="v2"><title>AZ-104 course v2</title></head>
<body>
<h1>AZ-104 learner portal: v2</h1>
<p>Release: v2. A new course landing page, ready for a safe release.</p>
<p id="slot-label"><%= Server.HtmlEncode(ConfigurationManager.AppSettings["LAB_SLOT"] ?? Environment.GetEnvironmentVariable("APPSETTING_LAB_SLOT") ?? "unset") %></p>
<p id="hostname"><%= Server.HtmlEncode(Request.Url.Host) %></p>
<!-- The LAB_SLOT label stays with its slot when course code swaps. -->
</body>
</html>
