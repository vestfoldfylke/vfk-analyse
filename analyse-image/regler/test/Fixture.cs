using Microsoft.AspNetCore.Components;
namespace Test;
public class Fixture(IJSRuntime js, AppDb db)
{
    public void M(string userHtml, string id)
    {
        // ruleid: vfk-blazor-markupstring
        var a = (MarkupString)userHtml;
        // ruleid: vfk-blazor-markupstring
        var b = new MarkupString(userHtml);
        // ok: vfk-blazor-markupstring
        var c = (MarkupString)"<b>fast</b>";
        // ruleid: vfk-blazor-js-eval
        js.InvokeVoidAsync("eval", userHtml);
        // ruleid: vfk-blazor-js-eval
        js.InvokeAsync<string>("eval", userHtml);
        // ok: vfk-blazor-js-eval
        js.InvokeVoidAsync("app.focus", id);
        // ruleid: vfk-efcore-raw-sql
        db.Database.ExecuteSqlRaw($"DELETE FROM t WHERE id = {id}");
        // ruleid: vfk-efcore-raw-sql
        db.Users.FromSqlRaw("SELECT * FROM u WHERE id = " + id);
        // ok: vfk-efcore-raw-sql
        db.Users.FromSqlRaw("SELECT * FROM u WHERE id = {0}", id);
        // ok: vfk-efcore-raw-sql
        db.Database.ExecuteSql($"DELETE FROM t WHERE id = {id}");
        int[] xs = [1, 2, 3];
    }

    public void Configure(WebApplication app, CorsPolicyBuilder p, HttpClientHandler h)
    {
        // ruleid: vfk-aspnet-disable-antiforgery
        app.MapPost("/x", () => 1).DisableAntiforgery();
        // ruleid: vfk-aspnet-cors-any-origin
        p.AllowAnyOrigin();
        // ruleid: vfk-aspnet-cors-any-origin
        p.SetIsOriginAllowed(_ => true);
        // ok: vfk-aspnet-cors-any-origin
        p.WithOrigins("https://example.no");
        // ruleid: vfk-aspnet-allow-anonymous
        app.MapGet("/health", () => "ok").AllowAnonymous();
        var tvp = new TokenValidationParameters
        {
            ValidateIssuer = true,
            // ruleid: vfk-aspnet-token-validation-disabled
            ValidateLifetime = false,
        };
        // ruleid: vfk-aspnet-cert-validation-bypass
        h.ServerCertificateCustomValidationCallback = (m, c, ch, e) => true;
        // ruleid: vfk-aspnet-require-https-metadata-false
        o.RequireHttpsMetadata = false;
        // ruleid: vfk-aspnet-cookie-insecure
        o.Cookie.SecurePolicy = CookieSecurePolicy.SameAsRequest;
        // ok: vfk-aspnet-cookie-insecure
        o.Cookie.SecurePolicy = CookieSecurePolicy.Always;
        // ruleid: vfk-blazor-detailed-errors
        builder.Services.AddServerSideBlazor(o => o.DetailedErrors = true);
    }
}
