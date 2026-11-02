import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:cryptography/cryptography.dart';
import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_server_client.dart';
import 'package:path_provider/path_provider.dart';

void main()=>runApp(const MaterialApp(home:ProbePage()));
class ProbePage extends StatefulWidget {
  const ProbePage({super.key});
  @override
  State<ProbePage> createState()=>_ProbeState();
}
class _ProbeState extends State<ProbePage> {
  final lines=<String>[];
  final reports=<Map<String,dynamic>>[];
  Uint8List? image;
  RTCPeerConnection? active;
  MqttServerClient? mqtt;
  bool disposed=false;
  void log(String value) {if(mounted) setState(()=>lines.add(value));}
  @override
  void initState() {super.initState();run();}
  Future<void> run() async {
    try {
      final directory=await getApplicationSupportDirectory();
      final encoded=await File('${directory.path}/probe-pairing.txt').readAsString();
      final config=jsonDecode(utf8.decode(base64Url.decode(encoded.trim()))) as Map<String,dynamic>;
      for(final stun in ['stun:stun.cloudflare.com:3478','stun:stun.l.google.com:19302']) {
        if(disposed) break;
        await attempt(config,stun,directory);
        await File('${directory.path}/direct-report.json').writeAsString(jsonEncode(reports));
      }
      log('آزمون تمام شد؛ هیچ TURN یا رلهٔ تصویری استفاده نشد.');
    } catch(error) {log('Error: $error');}
  }
  Future<void> attempt(Map<String,dynamic> config,String stun,Directory directory) async {
    final random=Random.secure();
    final sid=List.generate(16,(_)=>random.nextInt(256).toRadixString(16).padLeft(2,'0')).join();
    final result=<String,dynamic>{'stun':stun,'started':DateTime.now().toIso8601String(),'ice':<String>[],'frames':0};
    reports.add(result);
    final aes=AesGcm.with256bits();
    final key=SecretKey(base64Decode(config['key'] as String));
    final client=MqttServerClient.withPort(config['broker'] as String,'rtc-$sid',(config['broker_port'] as num).toInt())
      ..secure=true..keepAlivePeriod=20..logging(on:false);
    mqtt=client;
    StreamSubscription<dynamic>? subscription;
    Timer? ticker;
    RTCPeerConnection? pc;
    try {
      log('شروع: $stun');
      await client.connect().timeout(const Duration(seconds:12));
      final answer=Completer<Map<String,dynamic>>();
      final subscribed=Completer<void>();
      final topic='${config['topic']}/webrtc';
      subscription=client.updates!.listen((messages) async {
        for(final item in messages) {
          try {
            final message=item.payload as MqttPublishMessage;
            final raw=base64Decode(MqttPublishPayload.bytesToStringAsString(message.payload.message));
            final clear=await aes.decrypt(SecretBox.fromConcatenation(raw,nonceLength:12,macLength:16),secretKey:key,aad:utf8.encode('homa-rtc-probe:answer'));
            final value=jsonDecode(utf8.decode(clear)) as Map<String,dynamic>;
            if(value['sid']==sid && !answer.isCompleted) answer.complete(value);
          } catch(_) {}
        }
      });
      client.onSubscribed=(value) {if(value=='$topic/answer/$sid' && !subscribed.isCompleted) subscribed.complete();};
      client.subscribe('$topic/answer/$sid',MqttQos.atLeastOnce);
      await subscribed.future.timeout(const Duration(seconds:8));
      pc=await createPeerConnection({'iceServers':[{'urls':stun}],'iceTransportPolicy':'all'});
      active=pc;
      final gathered=Completer<void>();
      final finished=Completer<void>();
      pc.onIceGatheringState=(state) {
        if(state==RTCIceGatheringState.RTCIceGatheringStateComplete && !gathered.isCompleted) gathered.complete();
      };
      pc.onIceConnectionState=(state) {
        (result['ice'] as List).add(state.name);log('ICE: ${state.name}');
        if(state==RTCIceConnectionState.RTCIceConnectionStateFailed && !finished.isCompleted) finished.complete();
      };
      final channel=await pc.createDataChannel('camera',RTCDataChannelInit()..ordered=true);
      channel.onMessage=(message) async {
        if(message.isBinary) {
          final jpeg=message.binary;
          if(jpeg.length>3 && jpeg[0]==255 && jpeg[1]==216) {
            result['frames']=(result['frames'] as int)+1;
            if(mounted) setState(()=>image=jpeg);
            await File('${directory.path}/direct-frame.jpg').writeAsBytes(jpeg);
            log('تصویر مستقیم: ${result['frames']} (${jpeg.length} bytes)');
            if((result['frames'] as int)>=3 && !finished.isCompleted) finished.complete();
          }
        }
      };
      ticker=Timer.periodic(const Duration(seconds:1),(_) {
        if(channel.state==RTCDataChannelState.RTCDataChannelOpen) channel.send(RTCDataChannelMessage('frame'));
      });
      await pc.setLocalDescription(await pc.createOffer());
      await gathered.future.timeout(const Duration(seconds:15),onTimeout:(){});
      final local=await pc.getLocalDescription();
      result['local_candidates']=local!.sdp!.split('\n').where((v)=>v.startsWith('a=candidate:')).toList();
      final box=await aes.encrypt(utf8.encode(jsonEncode({'sid':sid,'stun':stun,'sdp':local.sdp,'ts':DateTime.now().millisecondsSinceEpoch/1000})),secretKey:key,aad:utf8.encode('homa-rtc-probe:offer'));
      final builder=MqttClientPayloadBuilder()..addUTF8String(base64Encode(box.concatenation()));
      client.publishMessage('$topic/offer',MqttQos.atLeastOnce,builder.payload!,retain:false);
      final remote=await answer.future.timeout(const Duration(seconds:35));
      result['remote_candidates']=(remote['sdp'] as String).split('\n').where((v)=>v.startsWith('a=candidate:')).toList();
      await pc.setRemoteDescription(RTCSessionDescription(remote['sdp'] as String,'answer'));
      await finished.future.timeout(const Duration(seconds:45),onTimeout:() {result['timeout']=true;});
      result['final_ice']=pc.iceConnectionState?.name;
      result['stats']=(await pc.getStats()).where((s)=>['candidate-pair','local-candidate','remote-candidate'].contains(s.type))
        .map((s)=>{'type':s.type,'id':s.id,'values':s.values}).toList();
      log('نتیجه: ${result['frames']} تصویر، ${result['final_ice']}');
    } catch(error) {result['error']=error.toString();log('ناموفق: $error');}
    finally {ticker?.cancel();await pc?.close();await subscription?.cancel();client.disconnect();}
  }
  @override
  void dispose() {disposed=true;active?.close();mqtt?.disconnect();super.dispose();}
  @override
  Widget build(BuildContext context)=>Directionality(textDirection:TextDirection.rtl,child:Scaffold(
    appBar:AppBar(title:const Text('آزمون WebRTC مستقیم')),
    body:ListView(padding:const EdgeInsets.all(16),children:[
      const Text('بدون TURN؛ MQTT فقط برای هماهنگی است.'),
      if(image!=null) Image.memory(image!,gaplessPlayback:true),
      for(final line in lines) Padding(padding:const EdgeInsets.only(top:8),child:Text(line)),
    ])));
}
