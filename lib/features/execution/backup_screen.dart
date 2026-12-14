import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../../data/services/portable_backup.dart';
import '../../state/app_state.dart';

class BackupScreen extends ConsumerStatefulWidget{
  const BackupScreen({super.key});
  @override ConsumerState<BackupScreen> createState()=>_BackupState();
}
class _BackupState extends ConsumerState<BackupScreen>{
  final password=TextEditingController(),repeat=TextEditingController();
  bool busy=false;
  String status='';
  @override void dispose(){password.dispose();repeat.dispose();super.dispose();}
  Future<void> run(bool restore)async{
    if(busy)return;
    setState((){busy=true;status='';});
    try{
      final pass=password.text;
      if(pass.length<12||(!restore&&pass!=repeat.text))throw StateError('Use at least 12 characters and match both entries for export.');
      final writer=ref.read(appDataProvider.notifier);
      final dir=Directory(p.join((await getApplicationDocumentsDirectory()).path,'tickoff_attachments'));
      if(!restore){
        final data=await writer.backupData(dir);
        final bytes=await compute(sealBackup,(data,pass));
        final file=await FilePicker.platform.saveFile(dialogTitle:'Save encrypted backup',
          fileName:'Tazkiyane-${DateTime.now().millisecondsSinceEpoch}.tzk',bytes:bytes);
        status=file==null?'Export cancelled':'Encrypted backup exported · ${(data["media"] as Map).length} attachments';
      }else{
        final selection=await FilePicker.platform.pickFiles(type:FileType.any,withData:false);
        final path=selection?.files.single.path;
        if(path==null)return;
        final file=File(path);
        if(await file.length()>maxArchive)throw StateError('File exceeds 32 MiB.');
        final data=await compute(unlockBackup,(await file.readAsBytes(),pass));
        if(!mounted)return;
        final snapshot=ref.read(appDataProvider).requireValue;
        final rows=data['tables'] as Map;
        final confirm=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(
          title:const Text('Replace all current data?'),
          content:SingleChildScrollView(child:Text('Backup from ${data["created"]}\n\n${rows["tasks"].length} tasks · ${rows["habits"].length} habits · ${rows["notes"].length} notes · ${data["media"].length} attachments\n\nNewer changes on this device will be lost. Export your current data before replacing it.')),
          actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('Cancel')),
            FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Replace data'))]));
        if(confirm!=true||!mounted)return;
        await writer.restoreData(data,dir,snapshot);
        if(mounted){
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Backup restored')));
          context.go('/dashboard');
        }
      }
    }catch(e){
      status=e is StateError?e.message:'Could not ${restore?"restore":"export"} backup. Check the password, file and storage.';
    }finally{if(mounted)setState(()=>busy=false);}
  }
  @override Widget build(BuildContext context)=>PopScope(canPop:!busy,child:Scaffold(
    appBar:AppBar(title:const Text('Backup and restore')),
    body:ListView(padding:const EdgeInsets.all(20),children:[
      const Text('Includes app records, photos, audio and videos. Save outside the app. Encrypted backups up to 32 MiB are supported. A lost password cannot be recovered.'),
      TextField(controller:password,enabled:!busy,obscureText:true,decoration:const InputDecoration(labelText:'Backup password')),
      TextField(controller:repeat,enabled:!busy,obscureText:true,decoration:const InputDecoration(labelText:'Repeat password for export')),
      const SizedBox(height:20),
      if(busy)const LinearProgressIndicator(),
      FilledButton(onPressed:busy?null:()=>run(false),child:const Text('Export encrypted backup')),
      OutlinedButton(onPressed:busy?null:()=>run(true),child:const Text('Preview and restore')),
      Text(status),
    ])));
}
