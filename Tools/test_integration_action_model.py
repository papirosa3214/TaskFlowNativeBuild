#!/usr/bin/env python3
"""Compile only the wire model on macOS; no simulator or app build."""
from pathlib import Path
import subprocess,tempfile
root=Path(__file__).resolve().parents[1]
source=(root/'Sources/Core/Models/IntegrationAction.swift').read_text()
harness=r'''
let fixture = #"{"id":"action","title":"Приложение","state":"ready","revision":3,"statusText":"Готово","fields":[{"key":"body","label":"Текст","value":"Исходное","multiline":true}],"operations":[{"id":"save","label":"Сохранить","requiresClean":false}],"attachments":[],"note":null,"error":null,"message":null}"#
let decoder=JSONDecoder()
let value=try decoder.decode(IntegrationActionDocument.self,from:Data(fixture.utf8))
precondition(value.id == "action" && value.revision == 3 && value.fields[0].value == "Исходное")
precondition(value.operations[0].id == "save" && value.operations[0].requiresClean == false)
let command=IntegrationActionCommand(requestId:"stable-request",operation:"save",revision:value.revision,fields:["body":"Изменено"])
let data=try JSONEncoder().encode(command)
let body=try JSONSerialization.jsonObject(with:data) as! [String:Any]
precondition(body["requestId"] as? String == "stable-request")
precondition(body["accountId"] == nil && body["resourceId"] == nil)
precondition((body["fields"] as? [String:String])?["body"] == "Изменено")
let send=IntegrationActionCommand(requestId:"send-request",operation:"send",revision:3,fields:nil)
let sent=try JSONSerialization.jsonObject(with:JSONEncoder().encode(send)) as! [String:Any]
precondition(sent["fields"] == nil)
print("wire model: decode/command identity/field encoding/send snapshot PASS")
'''
with tempfile.TemporaryDirectory(prefix='integration-action-host-') as td:
 p=Path(td);(p/'main.swift').write_text(source+'\n'+harness)
 subprocess.run(['swiftc','-j','1',str(p/'main.swift'),'-o',str(p/'check')],check=True,timeout=30)
 subprocess.run([str(p/'check')],check=True,timeout=30)
