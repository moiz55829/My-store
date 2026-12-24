import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:sqflite/sqflite.dart';
import 'main.dart';
import 'invoice_printing.dart';

class BusinessModulesPage extends StatefulWidget {
  const BusinessModulesPage({super.key});
  @override State<BusinessModulesPage> createState()=>_BusinessModulesPageState();
}
class _BusinessModulesPageState extends State<BusinessModulesPage> {
  int tab=0; String message=''; Map<String,Object?>? savedSupplierPayment;
  final db=StoreDb.instance.db;
  Future<List<Map<String,Object?>>> load(String table)=>db.query(table,orderBy:'id DESC');
  Future<void> addPurchase() async {
    final s=TextEditingController(),i=TextEditingController(),q=TextEditingController(),r=TextEditingController(),p=TextEditingController(text:'0');
    final ok=await _dialog('Purchase invoice',[s,i,q,r,p],['Supplier','Item','Quantity','Purchase rate','Paid amount']);
    if(ok!=true)return;
    final supplier=s.text.trim(),item=i.text.trim(),qty=double.tryParse(q.text)??0,rate=double.tryParse(r.text)??0,paid=double.tryParse(p.text)??0;
    for(final c in [s,i,q,r,p]){c.dispose();}
    if(supplier.isEmpty||item.isEmpty||qty<=0||rate<0||paid<0){setState(()=>message='Please enter valid purchase details.');return;}
    final total=qty*rate,received=paid>total?total:paid,due=total-received,now=DateTime.now().toIso8601String(),ref='PUR-'+DateFormat('yyMMddHHmmss').format(DateTime.now());
    await db.transaction((t)async{
      await t.insert('suppliers',{'name':supplier,'balance':0},conflictAlgorithm:ConflictAlgorithm.ignore);
      final found=await t.query('items',where:'lower(name)=?',whereArgs:[item.toLowerCase()],limit:1);
      int id;
      if(found.isEmpty){
        final nextId = Sqflite.firstIntValue(
          await t.rawQuery('SELECT COALESCE(MAX(id), 0) + 1 FROM items')) ?? 1;
        final generatedCode = 'ITM-${nextId.toString().padLeft(6, '0')}';
        id=await t.insert('items',{'name':item,'code':generatedCode,'rate':rate,'stock':qty});
      }
      else{id=found.first['id'] as int;await t.rawUpdate('UPDATE items SET stock=stock+? WHERE id=?',[qty,id]);}
      await t.insert('purchases',{'number':ref,'supplier':supplier,'item':item,'qty':qty,'rate':rate,'total':total,'paid':received,'due':due,'createdAt':now});
      await t.insert('stock_movements',{'itemId':id,'itemName':item,'qtyDelta':qty,'reason':'Purchase','reference':ref,'createdAt':now});
      if(due>0){await t.rawUpdate('UPDATE suppliers SET balance=balance+? WHERE name=?',[due,supplier]);await t.insert('party_ledger',{'partyName':supplier,'amount':due,'entryType':'Purchase due','reference':ref,'createdAt':now});}
      if(received>0)await t.insert('cashbook',{'entryType':'Purchase payment','amount':-received,'method':'Cash','reference':ref,'createdAt':now});
      await t.insert('audit_logs',{'action':'PURCHASE_CREATED','details':ref+' '+supplier+' '+item,'createdAt':now});
    });
    setState(()=>message='Purchase saved: '+ref);
  }
  Future<void> addReturn() async {
    String kind='Sale Return';
    final party=TextEditingController(),item=TextEditingController(),qty=TextEditingController(),rate=TextEditingController(),note=TextEditingController();
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,sd)=>AlertDialog(title:const Text('Return invoice'),content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
      DropdownButtonFormField<String>(value:kind,items:const[DropdownMenuItem(value:'Sale Return',child:Text('Sale Return')),DropdownMenuItem(value:'Purchase Return',child:Text('Purchase Return'))],onChanged:(v)=>sd(()=>kind=v??'Sale Return')),
      TextField(controller:party,decoration:const InputDecoration(labelText:'Customer / Supplier')),
      TextField(controller:item,decoration:const InputDecoration(labelText:'Item name')),
      TextField(controller:qty,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Quantity')),
      TextField(controller:rate,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Rate')),
      TextField(controller:note,decoration:const InputDecoration(labelText:'Reason')),
    ])),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Save'))])));
    if(ok!=true)return;
    final p=party.text.trim(),i=item.text.trim(),q=double.tryParse(qty.text)??0,r=double.tryParse(rate.text)??0,k=kind,noteText=note.text.trim();
    for(final c in [party,item,qty,rate,note]){c.dispose();}
    if(p.isEmpty||i.isEmpty||q<=0||r<0){setState(()=>message='Return details invalid.');return;}
    final total=q*r,now=DateTime.now().toIso8601String(),ref='RET-'+DateFormat('yyMMddHHmmss').format(DateTime.now());
    await db.transaction((t)async{
      final found=await t.query('items',where:'lower(name)=?',whereArgs:[i.toLowerCase()],limit:1);int? id;
      if(found.isNotEmpty){id=found.first['id'] as int;await t.rawUpdate('UPDATE items SET stock=stock+? WHERE id=?',[k=='Sale Return'?q:-q,id]);}
      await t.insert('returns',{'number':ref,'kind':k,'party':p,'item':i,'qty':q,'rate':r,'total':total,'note':noteText,'createdAt':now});
      await t.insert('stock_movements',{'itemId':id,'itemName':i,'qtyDelta':k=='Sale Return'?q:-q,'reason':k,'reference':ref,'createdAt':now});
      if(k=='Sale Return'){await t.insert('customers',{'name':p,'balance':0},conflictAlgorithm:ConflictAlgorithm.ignore);await t.rawUpdate('UPDATE customers SET balance=balance-? WHERE name=?',[total,p]);}
      else{await t.insert('suppliers',{'name':p,'balance':0},conflictAlgorithm:ConflictAlgorithm.ignore);await t.rawUpdate('UPDATE suppliers SET balance=balance-? WHERE name=?',[total,p]);}
      await t.insert('party_ledger',{'partyName':p,'amount':-total,'entryType':k,'reference':ref,'createdAt':now});
      await t.insert('audit_logs',{'action':'RETURN_CREATED','details':ref+' '+k+' '+p+' '+i,'createdAt':now});
    });
    setState(()=>message='Return saved: '+ref);
  }
  Future<void> paySupplier() async {
    final supplier=TextEditingController(),amount=TextEditingController(),method=TextEditingController(text:'Cash');
    final ok=await _dialog('Pay supplier',[supplier,amount,method],['Supplier name','Amount PKR','Payment method']);
    if(ok==true){
      final name=supplier.text.trim(),value=double.tryParse(amount.text)??0,via=method.text.trim().isEmpty?'Cash':method.text.trim();
      if(name.isEmpty||value<=0||!value.isFinite){setState(()=>message='Supplier payment details invalid.');}
      else{
        final now=DateTime.now().toIso8601String(),ref='SP-'+DateFormat('yyMMddHHmmss').format(DateTime.now());
        await db.insert('suppliers',{'name':name,'balance':0},conflictAlgorithm:ConflictAlgorithm.ignore);
        final beforeRows=await db.query('suppliers',columns:['balance'],where:'name=?',whereArgs:[name],limit:1);
        final previousPayable=beforeRows.isEmpty?0.0:((beforeRows.first['balance'] as num?)?.toDouble()??0.0);
        await db.transaction((t)async{
          await t.rawUpdate('UPDATE suppliers SET balance=balance-? WHERE name=?',[value,name]);
          await t.insert('party_ledger',{'partyName':name,'amount':-value,'entryType':'Supplier payment','reference':ref,'createdAt':now});
          await t.insert('cashbook',{'entryType':'Supplier payment','amount':-value,'method':via,'reference':ref,'note':name,'createdAt':now});
          await t.insert('audit_logs',{'action':'SUPPLIER_PAYMENT','details':'$ref $name Rs $value via $via','createdAt':now});
        });
        final afterRows=await db.query('suppliers',columns:['balance'],where:'name=?',whereArgs:[name],limit:1);
        final remainingPayable=afterRows.isEmpty?0.0:((afterRows.first['balance'] as num?)?.toDouble()??0.0);
        setState((){
          message='Supplier payment saved: $ref';
          savedSupplierPayment={'receiptNo':ref,'supplier':name,'amount':value,'method':via,
            'previousPayable':previousPayable,'remainingPayable':remainingPayable,'createdAt':now};
        });
      }
    }
    supplier.dispose();amount.dispose();method.dispose();
  }
  Future<void> addExpense() async {
    final c=TextEditingController(),a=TextEditingController(),n=TextEditingController();
    final ok=await _dialog('Expense',[c,a,n],['Category','Amount PKR','Note']);
    if(ok==true){final cat=c.text.trim(),amount=double.tryParse(a.text)??0;if(cat.isNotEmpty&&amount>0){final now=DateTime.now().toIso8601String();await db.transaction((t)async{await t.insert('expenses',{'category':cat,'amount':amount,'method':'Cash','note':n.text,'createdAt':now});await t.insert('cashbook',{'entryType':'Expense: '+cat,'amount':-amount,'method':'Cash','note':n.text,'createdAt':now});});}}
    c.dispose();a.dispose();n.dispose();setState((){});
  }
  Future<bool?> _dialog(String title,List<TextEditingController> cs,List<String> labels)=>showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:Text(title),content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[for(var j=0;j<cs.length;j++)TextField(controller:cs[j],keyboardType:j>0&&j<cs.length-1?TextInputType.number:TextInputType.text,decoration:InputDecoration(labelText:labels[j]))])),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Save'))]));
  @override Widget build(BuildContext context)=>ListView(padding:const EdgeInsets.all(14),children:[
    const Text('Business modules',style:TextStyle(fontSize:23,fontWeight:FontWeight.bold)),
    Wrap(spacing:8,children:[
      FilledButton.tonal(onPressed:addPurchase,child:const Text('New Purchase')),
      FilledButton.tonal(onPressed:addReturn,child:const Text('New Return')),
      FilledButton.tonal(onPressed:paySupplier,child:const Text('Pay Supplier')),
      FilledButton.tonal(onPressed:addExpense,child:const Text('Add Expense')),
    ]),
    if(message.isNotEmpty)Padding(padding:const EdgeInsets.all(8),child:Text(message)),
    if(savedSupplierPayment!=null)
      FilledButton.tonalIcon(onPressed:() async {
        await InvoicePrinter.shareSupplierPaymentReceipt(payment:savedSupplierPayment!);
      },icon:const Icon(Icons.picture_as_pdf),label:const Text('Share supplier payment receipt PDF')),
    const SizedBox(height:10),
    SegmentedButton<int>(segments:const[ButtonSegment(value:0,label:Text('Purchases')),ButtonSegment(value:1,label:Text('Returns')),ButtonSegment(value:2,label:Text('Expenses')),ButtonSegment(value:3,label:Text('Cashbook'))],selected:{tab},onSelectionChanged:(v)=>setState(()=>tab=v.first)),
    FutureBuilder<List<Map<String,Object?>>>(future:load(['purchases','returns','expenses','cashbook'][tab]),builder:(ctx,s){if(!s.hasData)return const Center(child:CircularProgressIndicator());if(s.data!.isEmpty)return const Padding(padding:EdgeInsets.all(20),child:Text('No records yet'));return Column(children:s.data!.map((x)=>Card(child:ListTile(title:Text(tab==0?'Purchase '+(x['number']??'').toString():tab==1?'Return '+(x['kind']??'').toString():tab==2?'Expense '+(x['category']??'').toString():(x['entryType']??'Cashbook').toString()),subtitle:Text(x['item']?.toString()??x['note']?.toString()??x['supplier']?.toString()??''),trailing:Text('Rs '+((x['total']??x['amount']??0) as num).toStringAsFixed(2))))).toList());}),
  ]);
}
