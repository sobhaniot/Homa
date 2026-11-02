# سازگاری ساخت هما

منبع: بستهٔ رسمی `flutter_secure_storage_windows` نسخهٔ 3.1.2 از pub.dev.
مجوز اصلی BSD در LICENSE حفظ شده است.

تنها تغییر سورس: وابستگی `atlstr.h` با تبدیل رشتهٔ معادل Win32 در ابتدای
`windows/flutter_secure_storage_windows_plugin.cpp` جایگزین شده تا ساخت روی ابزار فعلی بدون نصب ATL انجام شود.
توابع رمزگذاری، Windows Credential Manager و قالب فایل امن اصلی افزونه تغییر نکرده‌اند.
تبدیل از CP_ACP مثل رفتار پیش‌فرض CA2W/CW2A اصلی استفاده می‌کند؛ نام کلید اتصال در این پروژه ASCII است.
