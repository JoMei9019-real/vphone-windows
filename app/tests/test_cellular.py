"""Loopback integration tests. No network service, real SIM or Apple image needed."""
from pathlib import Path
import ast, hashlib, json, os, socketserver, subprocess, tempfile, threading, unittest, zipfile
from types import SimpleNamespace

ROOT = Path(__file__).resolve().parents[2]

class Handler(socketserver.StreamRequestHandler):
    def handle(self):
        assert self.rfile.readline() == b'CONNECT 1339\n'
        self.wfile.write(b'OK 1339\n')
        assert self.rfile.readline().strip() == b'POST /v1/rpc HTTP/1.1'
        headers = dict(line.decode().strip().split(': ',1) for line in iter(self.rfile.readline,b'\r\n'))
        msg = json.loads(self.rfile.read(int(headers['Content-Length'])))
        server = self.server
        result = {'result':server.state}
        if msg['method'] == 'cellular.set':
            p = msg['params']
            assert p.pop('expected_state') == server.state['state']
            assert type(p['enabled']) is bool and type(p['data_line']) is int
            assert type(p['line1_enabled']) is bool and type(p['line2_enabled']) is bool
            server.history.append(p)
            server.state.update(p)
            server.state['state'] += 1
        else:
            assert msg['method'] == 'cellular.get'
            if len(server.history) == 6:
                server.reads += 1
                if server.reads == 2:
                    result = {'result':dict(server.state, provider_running=False)}
                elif server.reads == 3:
                    result = {'error':{'code':'method_not_found'}}
        body = json.dumps(result).encode()
        self.wfile.write(b'HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: %d\r\nConnection: close\r\n\r\n'%len(body)+body)

class Cellular(unittest.TestCase):
    def test_incomplete_graphics_reply(self):
        # Use the actual HTTP reader and first-boot wrapper. The fake server
        # only accepts the first read and always closes the reply early.
        class ShortRead(socketserver.StreamRequestHandler):
            def handle(self):
                assert self.rfile.readline() == b'CONNECT 1339\n'
                self.wfile.write(b'OK 1339\n')
                request = self.rfile.readline()
                self.server.seen.append(request)
                assert request.startswith(b'GET /v1/files/content?path=')
                while self.rfile.readline() not in (b'\r\n', b''):
                    pass
                self.wfile.write(b'HTTP/1.1 200 OK\r\nContent-Length: 40\r\n\r\n1234')

        script = """
        $ErrorActionPreference = 'Stop'
        $Port = [int]$env:TEST_PORT
        $errors = $null
        $ast = [Management.Automation.Language.Parser]::ParseFile($env:TEST_CTL,[ref]$null,[ref]$errors)
        if ($errors.Count) { throw $errors[0] }
        foreach ($fn in $ast.FindAll({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and
          $n.Name -in 'Invoke-VphoneGLESSetup','Receive-VphoneGLESFile','Invoke-VphonedHttp','Enable-VphoneGLES'},$true)) {
            . ([scriptblock]::Create($fn.Extent.Text))
        }
        try { Invoke-VphoneGLESSetup $env:TEMP; throw 'expected a short read' }
        catch { if ($_.Exception.Message -notlike '*incomplete HTTP body*') { throw } }
        exit 0
        """
        with tempfile.TemporaryDirectory() as tmp, socketserver.TCPServer(('127.0.0.1',0), ShortRead) as server:
            server.seen = []
            folder = Path(tmp)
            (folder/'.opengles-pending').touch()
            thread = threading.Thread(target=server.serve_forever, daemon=True)
            thread.start()
            try:
                subprocess.run([os.environ.get('PWSH','pwsh'), '-NoProfile', '-Command', script],
                               env={**os.environ, 'TEMP':tmp, 'TEST_PORT':str(server.server_address[1]),
                                    'TEST_CTL':str(ROOT/'app/vphone-ctl.ps1')}, timeout=30, check=True)
            finally:
                server.shutdown()
                thread.join()
            self.assertEqual(len(server.seen), 2)
            self.assertEqual(server.seen[0], server.seen[1])
            self.assertTrue((folder/'.opengles-pending').exists())
            result = (folder/'opengl-es.log').read_text()
            self.assertIn('Read active boot folder (attempt 2)', result)
            self.assertIn('4 of 40 bytes received', result)

    def test_worker(self):
        with socketserver.TCPServer(('127.0.0.1',0),Handler) as server:
            server.state = dict(state=7,provider_running=True,enabled=True,carrier1='Carrier',carrier2='Carrier 2',
                                line1='nr',line2='off',line1_enabled=True,line2_enabled=False,data_line=1,voice_line=1)
            server.history,server.reads = [],0
            thread = threading.Thread(target=server.serve_forever,daemon=True)
            thread.start()
            try:
                subprocess.run([os.environ.get('PWSH','pwsh'),'-NoProfile','-File',str(Path(__file__).with_name('cellular.ps1')),
                                '-Port',str(server.server_address[1])],timeout=45,check=True)
            finally:
                server.shutdown()
                thread.join()
            self.assertEqual([x['line1'] for x in server.history],['nr','nr','lte','wcdma','off','off'])
            self.assertEqual(server.history[1]['data_line'],2)
            self.assertFalse(server.history[-1]['enabled'])

    @unittest.skipUnless(os.environ.get('VPHONE_GUEST_ZIP'), 'supply VPhone 3.5.1 package for offline maker checks')
    def test_resources(self):
        # Exercise only platform-independent production code from the Windows maker.
        import contextlib
        src = ROOT / 'maker/vphone_make.py'
        code = ast.parse(src.read_text(encoding='utf-8'))
        keep = {'resources','install_cellular','Failed','read','write','PARTS'}
        code.body = [n for n in code.body if getattr(n,'name','') in keep or
                     (isinstance(n,ast.Assign) and getattr(n.targets[0],'id',None)=='PARTS')]
        with tempfile.TemporaryDirectory() as tmp:
            def upload(cmd, data=None):
                if data is not None:
                    staged.append(data)
            staged = []
            ns = dict(os=os, zipfile=zipfile, hashlib=hashlib, contextlib=contextlib, M=SimpleNamespace(files=tmp),
                      CLI_URL='%s/%s', ROMS=dict(name='placeholder.zip',sha='placeholder'), remove=lambda _:None,
                      ssh=upload, ssh_raw=lambda _:SimpleNamespace(returncode=0,stdout=staged[-1]), progress=lambda _:None)
            exec(compile(code,str(src),'exec'),ns)
            raw = Path(os.environ['VPHONE_GUEST_ZIP']).read_bytes()
            self.assertEqual(len(raw),ns['PARTS']['size'])
            self.assertEqual(hashlib.sha256(raw).hexdigest(),ns['PARTS']['sha'])
            (Path(tmp)/ns['PARTS']['name']).write_bytes(raw)
            with zipfile.ZipFile(Path(tmp)/'placeholder.zip','w') as z:
                for k in ('OpenAVB','OpenSEP'):
                    z.writestr('VPhone.bundle/Contents/Resources/'+k+'/'+k+'.bin', b'fixture')
            ns['resources']()
            ns['install_cellular']()
            daemon = (Path(tmp)/'resources/guest-resources/vphoned').read_bytes()
            for method in (b'cellular.get',b'cellular.set',b'provider_running'):
                self.assertIn(method,daemon)
            self.assertEqual(len(staged),1)
            ns['ssh_raw']=lambda _:SimpleNamespace(returncode=0,stdout=b'partial')
            with self.assertRaises(ns['Failed']): ns['install_cellular']()
            (Path(tmp)/'resources/guest-resources/libvphonecellular.dylib').write_bytes(b'changed')
            with self.assertRaises(ns['Failed']): ns['install_cellular']()

if __name__ == '__main__': unittest.main()
