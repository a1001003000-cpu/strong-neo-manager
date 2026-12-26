import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:path_provider/path_provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

const navy = Color(0xFF101B35);
const blue = Color(0xFF315CF5);
const green = Color(0xFF18A77A);
final money = NumberFormat('#,##0.##', 'en_US');
final GlobalKey<NavigatorState> appNavigatorKey = GlobalKey<NavigatorState>();
String dateText(DateTime? d) => d == null ? '—' : DateFormat('yyyy/MM/dd').format(d);
DateTime? parseDate(String? s) => s == null ? null : DateTime.tryParse(s);

// WhatsApp wa.me requires an international number without the leading plus.
// Convert Jordanian local mobile numbers such as 079xxxxxxx to 96279xxxxxxx.
String whatsappNumber(String value) {
  // Accept 079..., 96279..., +96279..., and 0096279...
  var digits = value.replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.startsWith('00')) digits = digits.substring(2);
  if (digits.startsWith('962')) digits = digits.substring(3);
  if (digits.startsWith('0')) digits = digits.substring(1);
  if (digits.length == 9 && digits.startsWith('7')) return '962$digits';
  // Preserve other international numbers instead of guessing their country.
  return digits;
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const StrongNeoApp());
}

class Client {
  String id, name, phone, service, username, password, notes;
  double amount, paid;
  DateTime start, end;
  bool active;
  Client({required this.id, required this.name, required this.phone, required this.service,
    required this.username, required this.password, required this.notes, required this.amount,
    required this.paid, required this.start, required this.end, this.active = true});
  double get debt => (amount - paid).clamp(0, double.infinity).toDouble();
  Map<String,dynamic> toJson() => {'id':id,'name':name,'phone':phone,'service':service,
    'username':username,'password':password,'notes':notes,'amount':amount,'paid':paid,
    'start':start.toIso8601String(),'end':end.toIso8601String(),'active':active};
  factory Client.fromJson(Map<String,dynamic> j) => Client(
    id:j['id'] ?? DateTime.now().microsecondsSinceEpoch.toString(), name:j['name'] ?? '',
    phone:j['phone'] ?? '', service:j['service'] ?? 'STRONG 8K', username:j['username'] ?? '',
    password:j['password'] ?? '', notes:j['notes'] ?? '', amount:(j['amount'] ?? 0).toDouble(),
    paid:(j['paid'] ?? 0).toDouble(), start:DateTime.tryParse(j['start'] ?? '') ?? DateTime.now(),
    end:DateTime.tryParse(j['end'] ?? '') ?? DateTime.now(), active:j['active'] ?? true);
}

class StrongNeoApp extends StatefulWidget {
  const StrongNeoApp({super.key});
  @override State<StrongNeoApp> createState() => _StrongNeoAppState();
}
class _StrongNeoAppState extends State<StrongNeoApp> {
  List<Client> clients = [];
  bool loaded = false;
  int tab = 0;
  @override void initState() { super.initState(); load(); }
  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString('clients_v1');
    if (raw != null) {
      try { clients = (jsonDecode(raw) as List).map((e) => Client.fromJson(e)).toList(); } catch (_) {}
    }
    if (mounted) setState(() => loaded = true);
  }
  Future<void> save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('clients_v1', jsonEncode(clients.map((e) => e.toJson()).toList()));
  }
  Future<void> upsert(Client c) async {
    final i = clients.indexWhere((x) => x.id == c.id);
    setState(() { if (i < 0) { clients.insert(0,c); } else { clients[i] = c; } });
    await save();
  }
  Future<void> remove(Client c) async {
    setState(() => clients.removeWhere((x) => x.id == c.id)); await save();
  }
  Future<void> exportBackup() async {
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/strong_neo_backup_${DateTime.now().millisecondsSinceEpoch}.json');
    await file.writeAsString(const JsonEncoder.withIndent('  ').convert({'app':'Strong Neo Manager','version':1,'clients':clients.map((e)=>e.toJson()).toList()}));
    await Share.shareXFiles([XFile(file.path)], text:'نسخة احتياطية من STRONG 8K & NEO 4K PRO');
  }
  Future<void> importBackup() async {
    final result = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions:['json'], withData:true);
    if (result == null) return;
    try {
      final bytes = result.files.single.bytes ?? await File(result.files.single.path!).readAsBytes();
      final data = jsonDecode(utf8.decode(bytes));
      final list = (data['clients'] as List).map((e)=>Client.fromJson(e)).toList();
      setState(() => clients = list); await save();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('تم استيراد النسخة الاحتياطية بنجاح')));
    } catch (_) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('ملف النسخة الاحتياطية غير صالح'))); }
  }
  @override Widget build(BuildContext context) {
    if (!loaded) return const MaterialApp(home: Scaffold(body: Center(child:CircularProgressIndicator())));
    final pages = [
      Dashboard(clients:clients, onAdd:()=>openForm(), onSelect:(c)=>openDetails(c), onScan:scanQr),
      ClientsPage(clients:clients, onAdd:()=>openForm(), onSelect:openDetails),
      FinancePage(clients:clients),
      SettingsPage(onExport:exportBackup, onImport:importBackup),
    ];
    return MaterialApp(navigatorKey: appNavigatorKey, debugShowCheckedModeBanner:false, title:'Strong Neo Manager',
      theme:ThemeData(useMaterial3:true, colorScheme:ColorScheme.fromSeed(seedColor:blue, brightness:Brightness.light),
        scaffoldBackgroundColor:const Color(0xFFF5F7FC), appBarTheme:const AppBarTheme(backgroundColor:Colors.white, foregroundColor:navy, centerTitle:false),
        inputDecorationTheme:InputDecorationTheme(filled:true,fillColor:const Color(0xFFF5F7FC),border:OutlineInputBorder(borderRadius:BorderRadius.circular(14),borderSide:BorderSide.none))),
      home:Directionality(textDirection:ui.TextDirection.rtl, child:Scaffold(
        appBar:AppBar(title:const Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text('STRONG 8K  •  NEO 4K PRO',style:TextStyle(fontWeight:FontWeight.w900,fontSize:17)),
          Text('إدارة الاشتراكات والعملاء',style:TextStyle(fontSize:11,color:Colors.black54))])),
        body:pages[tab],
        floatingActionButton:tab==1 ? FloatingActionButton.extended(onPressed:()=>openForm(),icon:const Icon(Icons.person_add_alt_1),label:const Text('إضافة عميل')) : null,
        bottomNavigationBar:NavigationBar(selectedIndex:tab,onDestinationSelected:(v)=>setState(()=>tab=v),
          destinations:const [NavigationDestination(icon:Icon(Icons.dashboard_outlined),selectedIcon:Icon(Icons.dashboard),label:'الرئيسية'),
            NavigationDestination(icon:Icon(Icons.people_outline),selectedIcon:Icon(Icons.people),label:'العملاء'),
            NavigationDestination(icon:Icon(Icons.payments_outlined),selectedIcon:Icon(Icons.payments),label:'المالية'),
            NavigationDestination(icon:Icon(Icons.settings_outlined),selectedIcon:Icon(Icons.settings),label:'الإعدادات')])
      )));
  }
  Future<void> scanQr() async {
    final data = await appNavigatorKey.currentState!.push<Map<String,String>>(
      MaterialPageRoute(builder: (_) => const ScanPage()),
    );
    if (data != null && mounted) await openForm(null, data);
  }
  Future<void> openForm([Client? c, Map<String,String>? qr]) async {
    final result = await appNavigatorKey.currentState!.push<Client>(MaterialPageRoute(builder:(_)=>ClientForm(existing:c, qrData:qr)));
    if (result != null) await upsert(result);
  }
  Future<void> openDetails(Client c) async {
    await appNavigatorKey.currentState!.push(MaterialPageRoute(builder:(_)=>ClientDetails(client:c,onEdit:()=>openForm(c),onDelete:()async{await remove(c); if(mounted) appNavigatorKey.currentState?.pop(); })));
  }
}

class Dashboard extends StatelessWidget {
  final List<Client> clients; final VoidCallback onAdd,onScan; final ValueChanged<Client> onSelect;
  const Dashboard({super.key,required this.clients,required this.onAdd,required this.onSelect,required this.onScan});
  @override Widget build(BuildContext context) {
    final now=DateTime.now(); final active=clients.where((c)=>c.active && c.end.isAfter(now)).length;
    final expired=clients.where((c)=>!c.end.isAfter(now)).length;
    final debt=clients.fold<double>(0,(s,c)=>s+c.debt);
    final revenue=clients.fold<double>(0,(s,c)=>s+c.paid);
    final due=clients.where((c)=>c.end.difference(now).inDays>=0 && c.end.difference(now).inDays<=7).toList();
    return ListView(padding:const EdgeInsets.all(16),children:[
      Container(padding:const EdgeInsets.all(20),decoration:BoxDecoration(gradient:const LinearGradient(colors:[navy,Color(0xFF263F78)]),borderRadius:BorderRadius.circular(22)),
        child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          const Text('أهلاً بك 👋',style:TextStyle(color:Colors.white70)),
          const SizedBox(height:7),const Text('إدارة اشتراكاتك بكل سهولة',style:TextStyle(color:Colors.white,fontSize:20,fontWeight:FontWeight.bold)),
          const SizedBox(height:18),Row(children:[Expanded(child:FilledButton.icon(onPressed:onAdd,icon:const Icon(Icons.add),label:const Text('عميل جديد'))),
            const SizedBox(width:10),Expanded(child:OutlinedButton.icon(style:OutlinedButton.styleFrom(foregroundColor:Colors.white,side:const BorderSide(color:Colors.white54)),onPressed:onScan,icon:const Icon(Icons.qr_code_scanner),label:const Text('قراءة QR')))])
        ])),
      const SizedBox(height:16),
      GridView.count(shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),crossAxisCount:2,mainAxisSpacing:12,crossAxisSpacing:12,childAspectRatio:1.65,
        children:[Metric(title:'إجمالي العملاء',value:'${clients.length}',icon:Icons.people,color:blue),
          Metric(title:'الاشتراكات النشطة',value:'$active',icon:Icons.verified,color:green),
          Metric(title:'اشتراكات منتهية',value:'$expired',icon:Icons.event_busy,color:Colors.deepOrange),
          Metric(title:'المبالغ المحصلة',value:'${money.format(revenue)} د.أ',icon:Icons.account_balance_wallet,color:navy),
          Metric(title:'الديون المتبقية',value:'${money.format(debt)} د.أ',icon:Icons.money_off,color:Colors.red),
          Metric(title:'تجديد خلال 7 أيام',value:'${due.length}',icon:Icons.notifications_active,color:Colors.purple)]),
      const SizedBox(height:20),const Text('بحاجة لمتابعة',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
      const SizedBox(height:8),
      if(due.isEmpty) const EmptyBox(text:'لا توجد اشتراكات تنتهي خلال الأيام السبعة القادمة'),
      ...due.map((c)=>ClientTile(client:c,onTap:()=>onSelect(c))),
      const SizedBox(height:12),const Text('آخر العملاء',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
      ...clients.take(5).map((c)=>ClientTile(client:c,onTap:()=>onSelect(c))),
    ]);
  }
}
class Metric extends StatelessWidget {
  final String title,value; final IconData icon; final Color color;
  const Metric({super.key,required this.title,required this.value,required this.icon,required this.color});
  @override Widget build(BuildContext context)=>Container(padding:const EdgeInsets.all(13),decoration:BoxDecoration(color:Colors.white,borderRadius:BorderRadius.circular(17)),
    child:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[
      Icon(icon,color:color),Text(value,style:const TextStyle(fontSize:17,fontWeight:FontWeight.w900,color:navy),maxLines:1,overflow:TextOverflow.ellipsis),
      Text(title,style:const TextStyle(color:Colors.black54,fontSize:12))]));
}
class ClientsPage extends StatefulWidget {
  final List<Client> clients; final VoidCallback onAdd; final ValueChanged<Client> onSelect;
  const ClientsPage({super.key,required this.clients,required this.onAdd,required this.onSelect});
  @override State<ClientsPage> createState()=>_ClientsPageState();
}
class _ClientsPageState extends State<ClientsPage>{
  String query='',service='الكل';
  @override Widget build(BuildContext context){
    final list=widget.clients.where((c)=>(service=='الكل'||c.service==service)&&('${c.name} ${c.phone} ${c.username}'.toLowerCase().contains(query.toLowerCase()))).toList();
    return Column(children:[
      Padding(padding:const EdgeInsets.fromLTRB(16,14,16,8),child:TextField(onChanged:(v)=>setState(()=>query=v),decoration:const InputDecoration(prefixIcon:Icon(Icons.search),hintText:'ابحث بالاسم أو رقم الهاتف أو اسم المستخدم'))),
      SingleChildScrollView(scrollDirection:Axis.horizontal,padding:const EdgeInsets.symmetric(horizontal:12),child:Row(children:['الكل','STRONG 8K','NEO 4K PRO'].map((s)=>Padding(padding:const EdgeInsets.symmetric(horizontal:4),child:ChoiceChip(label:Text(s),selected:service==s,onSelected:(_)=>setState(()=>service=s)))).toList())),
      Expanded(child:list.isEmpty?const EmptyBox(text:'لا يوجد عملاء مطابقون للبحث'):ListView.builder(padding:const EdgeInsets.all(12),itemCount:list.length,itemBuilder:(_,i)=>ClientTile(client:list[i],onTap:()=>widget.onSelect(list[i]))))
    ]);
  }
}
class ClientTile extends StatelessWidget {
  final Client client; final VoidCallback onTap;
  const ClientTile({super.key,required this.client,required this.onTap});
  @override Widget build(BuildContext context){
    final expired=client.end.isBefore(DateTime.now());
    return Card(color:Colors.white,elevation:0,margin:const EdgeInsets.symmetric(vertical:5),shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(15)),
      child:ListTile(onTap:onTap,leading:CircleAvatar(backgroundColor:client.service=='STRONG 8K'?const Color(0xFFE9EEFF):const Color(0xFFE6F7F1),child:Icon(Icons.person,color:client.service=='STRONG 8K'?blue:green)),
        title:Text(client.name,style:const TextStyle(fontWeight:FontWeight.bold)),subtitle:Text('${client.phone}\n${client.service} • ينتهي ${dateText(client.end)}',maxLines:2),
        isThreeLine:true,trailing:Icon(expired?Icons.error_outline:Icons.chevron_left,color:expired?Colors.red:Colors.grey)));
  }
}
class FinancePage extends StatelessWidget {
  final List<Client> clients; const FinancePage({super.key,required this.clients});
  @override Widget build(BuildContext context){
    final total=clients.fold<double>(0,(s,c)=>s+c.amount),paid=clients.fold<double>(0,(s,c)=>s+c.paid),debt=clients.fold<double>(0,(s,c)=>s+c.debt);
    return ListView(padding:const EdgeInsets.all(16),children:[
      const Text('الملخص المالي',style:TextStyle(fontSize:21,fontWeight:FontWeight.bold)),
      const SizedBox(height:14),Metric(title:'إجمالي قيمة الاشتراكات',value:'${money.format(total)} د.أ',icon:Icons.receipt_long,color:blue),
      const SizedBox(height:10),Metric(title:'المبالغ المحصلة',value:'${money.format(paid)} د.أ',icon:Icons.check_circle,color:green),
      const SizedBox(height:10),Metric(title:'الذمم والديون',value:'${money.format(debt)} د.أ',icon:Icons.pending_actions,color:Colors.red),
      const SizedBox(height:18),const Text('تفاصيل العملاء',style:TextStyle(fontWeight:FontWeight.bold,fontSize:17)),
      ...clients.map((c)=>Card(color:Colors.white,elevation:0,child:ListTile(title:Text(c.name),subtitle:Text('المطلوب ${money.format(c.amount)} • المدفوع ${money.format(c.paid)}'),trailing:Text('${money.format(c.debt)} د.أ',style:TextStyle(color:c.debt>0?Colors.red:green,fontWeight:FontWeight.bold)))))
    ]);
  }
}
class ClientForm extends StatefulWidget {
  final Client? existing;
  final Map<String, String>? qrData;
  const ClientForm({super.key, this.existing, this.qrData});

  @override
  State<ClientForm> createState() => _ClientFormState();
}

class _ClientFormState extends State<ClientForm> {
  final form = GlobalKey<FormState>();
  late final TextEditingController name, phone, user, pass, amount, paid, notes;
  String service = 'STRONG 8K';
  late DateTime start, end;

  @override
  void initState() {
    super.initState();
    final c = widget.existing;
    final q = widget.qrData ?? {};
    name = TextEditingController(text: c?.name ?? q['name'] ?? '');
    phone = TextEditingController(text: c?.phone ?? '');
    user = TextEditingController(text: c?.username ?? q['username'] ?? q['user'] ?? '');
    pass = TextEditingController(text: c?.password ?? q['password'] ?? '');
    amount = TextEditingController(text: c == null ? '' : c.amount.toString());
    paid = TextEditingController(text: c == null ? '' : c.paid.toString());
    notes = TextEditingController(text: c?.notes ?? '');
    service = c?.service ?? q['service'] ?? 'STRONG 8K';
    start = c?.start ?? DateTime.now();
    end = c?.end ?? DateTime.now().add(const Duration(days: 30));
  }

  @override
  void dispose() {
    for (final x in [name, phone, user, pass, amount, paid, notes]) {
      x.dispose();
    }
    super.dispose();
  }

  Future<void> pick(bool isStart) async {
    final d = await showDatePicker(
      context: context,
      initialDate: isStart ? start : end,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (d != null) setState(() => isStart ? start = d : end = d);
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: ui.TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.existing == null ? 'إضافة عميل' : 'تعديل بيانات العميل'),
        ),
        body: Form(
          key: form,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              DropdownButtonFormField<String>(
                initialValue: service,
                decoration: const InputDecoration(labelText: 'الخدمة'),
                items: ['STRONG 8K', 'NEO 4K PRO']
                    .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                    .toList(),
                onChanged: (v) => setState(() => service = v!),
              ),
              const SizedBox(height: 10),
              field(name, 'اسم العميل', required: true),
              field(phone, 'رقم الهاتف', required: true, type: TextInputType.phone),
              field(user, 'اسم المستخدم / بيانات الاشتراك'),
              field(pass, 'كلمة المرور'),
              Row(
                children: [
                  Expanded(child: field(amount, 'قيمة الاشتراك (د.أ)', type: TextInputType.number)),
                  const SizedBox(width: 8),
                  Expanded(child: field(paid, 'المبلغ المدفوع', type: TextInputType.number)),
                ],
              ),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => pick(true),
                      icon: const Icon(Icons.calendar_today),
                      label: Text('البداية: ${dateText(start)}'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => pick(false),
                      icon: const Icon(Icons.event),
                      label: Text('الانتهاء: ${dateText(end)}'),
                    ),
                  ),
                ],
              ),
              field(notes, 'ملاحظات', lines: 3),
              const SizedBox(height: 18),
              FilledButton(
                onPressed: () {
                  if (!form.currentState!.validate()) return;
                  if (end.isBefore(start)) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('تاريخ الانتهاء يجب أن يكون بعد البداية')),
                    );
                    return;
                  }
                  Navigator.pop(
                    context,
                    Client(
                      id: widget.existing?.id ?? DateTime.now().microsecondsSinceEpoch.toString(),
                      name: name.text.trim(),
                      phone: phone.text.trim(),
                      service: service,
                      username: user.text.trim(),
                      password: pass.text,
                      notes: notes.text.trim(),
                      amount: double.tryParse(amount.text) ?? 0,
                      paid: double.tryParse(paid.text) ?? 0,
                      start: start,
                      end: end,
                      active: true,
                    ),
                  );
                },
                child: const Text('حفظ بيانات العميل'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget field(
    TextEditingController controller,
    String label, {
    bool required = false,
    TextInputType type = TextInputType.text,
    int lines = 1,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextFormField(
        controller: controller,
        keyboardType: type,
        maxLines: lines,
        validator: required
            ? (v) => v == null || v.trim().isEmpty ? 'هذا الحقل مطلوب' : null
            : null,
        decoration: InputDecoration(labelText: label),
      ),
    );
  }
}

class ScanPage extends StatefulWidget {const ScanPage({super.key});@override State<ScanPage> createState()=>_ScanPageState();}
class _ScanPageState extends State<ScanPage>{
  final MobileScannerController scanner = MobileScannerController();
  bool done=false, readingImage=false;
  void handleCapture(BarcodeCapture capture){
    if(done)return;
    final raw=capture.barcodes.isEmpty ? null : capture.barcodes.first.rawValue;
    if(raw==null || raw.isEmpty)return;
    done=true;
    final data=<String,String>{};
    void addPair(String key, dynamic value) {
      if (value == null) return;
      final k = key.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
      const aliases = <String, String>{
        'user':'username','login':'username','userid':'username','account':'username',
        'pass':'password','pwd':'password','pin':'password',
        'customer':'name','customername':'name','fullname':'name',
        'mobile':'phone','phonenumber':'phone','telephone':'phone',
        'package':'service','product':'service'
      };
      final normalized = aliases[k] ?? k;
      if (['name','phone','service','username','password'].contains(normalized)) {
        data[normalized] = value.toString().trim();
      }
    }
    try {
      final decoded=jsonDecode(raw);
      if(decoded is Map) {
        decoded.forEach((k,v) {
          if (v is Map) {
            v.forEach((nestedKey,nestedValue) => addPair(nestedKey.toString(), nestedValue));
          } else {
            addPair(k.toString(),v);
          }
        });
      } else if(decoded is String) {
        addPair('username', decoded);
      }
    } catch (_) {
      // Support provider URLs such as get.php?username=...&password=...
      final uri = Uri.tryParse(raw);
      if (uri != null && uri.hasQuery) {
        uri.queryParameters.forEach(addPair);
      }
      for (final part in raw.split(RegExp(r'[\\n;&]'))) {
        final match = RegExp(r'^\\s*([^:=]+)\\s*[:=]\\s*(.*?)\\s*$').firstMatch(part);
        if (match != null) addPair(match.group(1)!, match.group(2));
      }
    }
    if (data.isEmpty) data['username'] = raw.trim();
    Navigator.pop(context,data);
  }
  Future<void> chooseQrImage() async {
    try {
      final result=await FilePicker.platform.pickFiles(type:FileType.image,allowMultiple:false);
      if(result==null)return;
      final path=result.files.single.path;
      if(path==null || path.isEmpty){
        if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('تعذّر فتح الصورة، جرّب اختيار صورة محفوظة على الجهاز')));
        return;
      }
      setState(()=>readingImage=true);
      await scanner.stop();
      final capture=await scanner.analyzeImage(path);
      if(!mounted)return;
      if(capture==null || capture.barcodes.isEmpty || capture.barcodes.first.rawValue==null){
        setState(()=>readingImage=false);
        await scanner.start();
        if(!mounted)return;
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('لم يتم العثور على QR واضح في الصورة. جرّب صورة أوضح وقصّ الرمز وحده.')));
      } else {
        handleCapture(capture);
      }
    } catch(e) {
      if(mounted){
        setState(()=>readingImage=false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('تعذرت قراءة الصورة: $e')));
        try{await scanner.start();}catch(_){}
      }
    }
  }
  @override void dispose(){scanner.dispose();super.dispose();}
  @override Widget build(BuildContext context)=>Directionality(textDirection:ui.TextDirection.rtl,child:Scaffold(
    appBar:AppBar(title:const Text('قراءة رمز QR'),actions:[IconButton(onPressed:readingImage?null:chooseQrImage,tooltip:'اختيار صورة QR من الهاتف',icon:const Icon(Icons.image_outlined))]),
    body:Stack(children:[
      MobileScanner(controller:scanner,onDetect:handleCapture),
      if(readingImage)Container(color:Colors.black54,child:const Center(child:Card(child:Padding(padding:EdgeInsets.all(20),child:Column(mainAxisSize:MainAxisSize.min,children:[CircularProgressIndicator(),SizedBox(height:12),Text('جاري قراءة صورة QR...')]))))),
      if(!readingImage)const Align(alignment:Alignment.bottomCenter,child:Padding(padding:EdgeInsets.all(24),child:Text('وجّه الكاميرا نحو الرمز أو اضغط أيقونة الصورة بالأعلى لاختياره من الهاتف',textAlign:TextAlign.center,style:TextStyle(color:Colors.white,fontSize:16))))
    ])));
}
class ClientDetails extends StatelessWidget {
  final Client client; final VoidCallback onEdit,onDelete;
  const ClientDetails({super.key,required this.client,required this.onEdit,required this.onDelete});
  @override Widget build(BuildContext context)=>Directionality(textDirection:ui.TextDirection.rtl,child:Scaffold(appBar:AppBar(title:const Text('ملف العميل'),actions:[IconButton(onPressed:onEdit,icon:const Icon(Icons.edit))]),
    body:ListView(padding:const EdgeInsets.all(16),children:[
      Container(padding:const EdgeInsets.all(20),decoration:BoxDecoration(color:navy,borderRadius:BorderRadius.circular(18)),child:Column(children:[
        const Icon(Icons.account_circle,size:55,color:Colors.white),Text(client.name,style:const TextStyle(color:Colors.white,fontSize:22,fontWeight:FontWeight.bold)),
        Text(client.service,style:const TextStyle(color:Colors.white70))])),
      const SizedBox(height:12),detail('رقم الهاتف',client.phone),detail('اسم المستخدم',client.username),detail('كلمة المرور',client.password),
      detail('تاريخ البداية',dateText(client.start)),detail('تاريخ الانتهاء',dateText(client.end)),
      detail('قيمة الاشتراك','${money.format(client.amount)} د.أ'),detail('المدفوع','${money.format(client.paid)} د.أ'),detail('المتبقي','${money.format(client.debt)} د.أ'),detail('ملاحظات',client.notes.isEmpty?'—':client.notes),
      const SizedBox(height:12),QrImageView(data:jsonEncode({'name':client.name,'phone':client.phone,'service':client.service,'username':client.username,'password':client.password}),size:170),
      OutlinedButton.icon(onPressed:()async{final msg='مرحباً ${client.name}، نذكّرك بأن اشتراك ${client.service} ينتهي بتاريخ ${dateText(client.end)}. للتجديد يرجى التواصل معنا.';final uri=Uri.parse('https://wa.me/${whatsappNumber(client.phone)}?text=${Uri.encodeComponent(msg)}');await launchUrl(uri,mode:LaunchMode.externalApplication);},icon:const Icon(Icons.chat),label:const Text('إرسال تذكير عبر واتساب')),
      TextButton.icon(onPressed:()=>showDialog(context:context,builder:(_)=>AlertDialog(title:const Text('حذف العميل؟'),content:const Text('سيتم حذف بيانات العميل من هذا الجهاز.'),actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('إلغاء')),FilledButton(onPressed:(){Navigator.pop(context);onDelete();},child:const Text('حذف'))])),icon:const Icon(Icons.delete_outline,color:Colors.red),label:const Text('حذف العميل',style:TextStyle(color:Colors.red)))
    ])));
  Widget detail(String k,String v)=>Card(color:Colors.white,elevation:0,child:ListTile(title:Text(k,style:const TextStyle(color:Colors.black54,fontSize:12)),subtitle:SelectableText(v,style:const TextStyle(fontWeight:FontWeight.w600))));
}
class SettingsPage extends StatelessWidget {
  final VoidCallback onExport,onImport; const SettingsPage({super.key,required this.onExport,required this.onImport});
  @override Widget build(BuildContext context)=>ListView(padding:const EdgeInsets.all(16),children:[
    const Text('الإعدادات والنسخ الاحتياطي',style:TextStyle(fontSize:20,fontWeight:FontWeight.bold)),
    const SizedBox(height:12),Card(color:Colors.white,elevation:0,child:Column(children:[
      ListTile(leading:const Icon(Icons.backup,color:blue),title:const Text('تصدير نسخة احتياطية'),subtitle:const Text('حفظ العملاء والاشتراكات في ملف JSON'),onTap:onExport),
      const Divider(height:1),ListTile(leading:const Icon(Icons.restore,color:green),title:const Text('استعادة نسخة احتياطية'),subtitle:const Text('استيراد ملف محفوظ سابقاً'),onTap:onImport)])),
    const SizedBox(height:14),const Card(color:Colors.white,elevation:0,child:Padding(padding:EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text('معلومات التطبيق',style:TextStyle(fontWeight:FontWeight.bold)),SizedBox(height:8),Text('Strong Neo Manager • الإصدار 1.0.0'),
      SizedBox(height:6),Text('يعمل التطبيق محلياً على الهاتف ولا يحتاج إلى اتصال بالإنترنت لإدارة البيانات.'),
      SizedBox(height:6),Text('احتفظ بنسخة احتياطية بشكل دوري. حذف التطبيق أو فقدان الهاتف قد يؤدي إلى فقدان البيانات غير المنسوخة.')
    ]))),
    const SizedBox(height:14),const Text('الخدمات المدعومة: STRONG 8K وNEO 4K PRO',textAlign:TextAlign.center,style:TextStyle(color:Colors.black54))
  ]);
}
class EmptyBox extends StatelessWidget {final String text;const EmptyBox({super.key,required this.text});@override Widget build(BuildContext context)=>Padding(padding:const EdgeInsets.all(30),child:Center(child:Text(text,textAlign:TextAlign.center,style:const TextStyle(color:Colors.black45))));}
