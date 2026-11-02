"""جداسازی کلاینت شبکه از رابط برای آزمون مستقل رمزگذاری و انتقال تصویر."""
from pathlib import Path
root=Path(__file__).resolve().parents[1]
target=root/'flutter'/'homa_camera'/'lib'/'homa_camera.dart'
source=target.read_text(encoding='utf8')
start=source.index('String _identity()')
end=source.index('class HomaCameraPage')
core=source[start:end]
directory=target.parent/'src'
directory.mkdir(exist_ok=True)
imports="""import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:cryptography/cryptography.dart';
import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_server_client.dart';
"""
(directory/'transport.dart').write_text(imports+core,encoding='utf8')
source=source[:start]+source[end:]
source=source.replace("import 'package:cryptography/cryptography.dart';","import 'src/transport.dart';\nexport 'src/transport.dart';")
for line in ["import 'package:mqtt_client/mqtt_client.dart';\n","import 'package:mqtt_client/mqtt_server_client.dart';\n","import 'dart:math';\n"]:
    source=source.replace(line,'')
target.write_text(source,encoding='utf8')
