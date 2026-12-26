"""Run with Python 3 and pyodbc. Uses the existing SRMS database on local SQL Express."""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from contextlib import closing
import json, os, secrets, threading, time, webbrowser, re
import pyodbc

pyodbc.pooling = False
driver = next((d for d in ('ODBC Driver 18 for SQL Server','ODBC Driver 17 for SQL Server') if d in pyodbc.drivers()), None)
if not driver:
    raise SystemExit('Install Microsoft ODBC Driver 17 or 18 for SQL Server.')
server = os.getenv('SRMS_SERVER', r'.\SQLEXPRESS')
connection = ('DRIVER={'+driver+'};SERVER='+server+
              ';DATABASE=SRMS;Trusted_Connection=Yes;Encrypt=Yes;TrustServerCertificate=Yes;')
roles = ['Admin','Instructor','TA','Student','Guest']
staff = roles[:3]
members = roles[:4]
# Fixed procedure, roles, ordered parameters and write level. Never accept a level from a client.
actions = {
    'Login': (roles,'',0),
    'GetCourses': (roles,'',0),
    'GetProfile': (members,'',0),
    'UpdateProfile': (staff,'FullName Email',2),
    'GetUsers': (['Admin'],'',0),
    'CreateUser': (['Admin'],'NewUsername NewPassword NewRole FullName Email StudentID Phone DOB Department',2),
    'ChangeUserRole': (['Admin'],'Target NewRole FullName Email StudentID',2),
    'GetPendingRequests': (['Admin'],'',0),
    'ApproveRoleRequest': (['Admin'],'RequestID',2),
    'DenyRoleRequest': (['Admin'],'RequestID',2),
    'GetTAStudents': (['TA'],'CourseID',0),
    'GetAttendance': (members,'',0),
    'AddAttendance': (staff,'StudentID CourseID Status',3),
    'UpdateAttendance': (staff,'AttendanceID Status',3),
    'GetGrades': (roles[:2],'',0),
    'GetMyPublishedGrades': (['Student'],'',0),
    'AddGrade': (roles[:2],'StudentID CourseID GradeValue',3),
    'UpdateGrade': (roles[:2],'GradeID GradeValue',3),
    'SetGradePublished': (roles[:2],'GradeID IsPublished',3),
    'GetSafeStatistics': (members,'CourseID',0),
    'SubmitRoleRequest': (['Student','TA'],'RequestedRole Reason Comments',2)
}
limits = dict(Username=50,NewUsername=50,Target=50,FullName=100,Email=100,Department=50,
              Phone=20,Reason=250,Comments=250,Password=256,NewPassword=256)
sessions = {}
lock = threading.RLock()

def expire():
    with lock:
        for key in list(sessions):
            if sessions[key][0] < time.monotonic():
                del sessions[key]

def field(data, key, optional=False):
    val = data.get(key,'')
    if not isinstance(val,str):
        raise ValueError
    if 'Password' not in key:
        val = val.strip()
    if not val and optional:
        return None
    if not val or len(val.encode('utf-16-le')) > 2*limits.get(key,30) or '\x00' in val:
        raise ValueError
    if key.endswith('ID'):
        if not val.isascii() or not val.isdigit() or not 0 < int(val) <= 2147483647:
            raise ValueError
        return int(val)
    if key in ('Status','IsPublished') and val not in ('0','1'):
        raise ValueError
    if key == 'GradeValue' and (not re.fullmatch(r'\d{1,3}(\.\d\d?)?',val) or float(val)>100):
        raise ValueError
    if key in ('NewRole','RequestedRole') and val not in roles:
        raise ValueError
    if key == 'NewPassword' and len(val)<8:
        raise ValueError
    return val

def run(db, proc, auth, data):
    _, fields, level = actions[proc]
    optional = {'Comments','Phone','Department','DOB'}
    if proc=='ChangeUserRole' or data.get('NewRole')=='Guest':
        optional.update(['FullName','Email'])
    if proc=='ChangeUserRole' or data.get('NewRole')!='Student':
        optional.add('StudentID')
    args = list(auth)+[field(data,k,k in optional) for k in fields.split()]
    if level:
        args.append(level)
    cur = db.cursor()
    cur.execute('EXEC dbo.'+proc+' '+','.join('?' for _ in args),args)
    rows = []
    while True:
        if cur.description:
            names = [col[0] for col in cur.description]
            rows.extend(dict(zip(names,row)) for row in cur.fetchall())
        if not cur.nextset():
            return rows

class Portal(BaseHTTPRequestHandler):
    def log_message(self,*args):
        pass

    def send(self,code,data):
        html = isinstance(data,bytes)
        body = data if html else json.dumps(data,default=str).encode()
        self.send_response(code)
        self.send_header('Content-Type',('text/html' if html else 'application/json')+'; charset=utf-8')
        self.send_header('Cache-Control','no-store')
        self.send_header('Content-Length',str(len(body)))
        self.send_header('X-Content-Type-Options','nosniff')
        self.send_header('Content-Security-Policy',"default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; connect-src 'self'; img-src data:; frame-ancestors 'none'; base-uri 'none'; form-action 'none'")
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        if self.path=='/' and self.headers.get('Host')==host:
            return self.send(200,Path(__file__).with_name('index.html').read_bytes())
        self.send(404,{})

    def do_POST(self):
        if (self.path!='/api' or self.headers.get('Host')!=host or
            self.headers.get('Origin')!=url or self.headers.get_content_type()!='application/json'):
            return self.send(403,{'error':'Access denied.'})
        try:
            size = int(self.headers.get('Content-Length','0'))
            if not 0<size<=16384:
                raise ValueError
            data = json.loads(self.rfile.read(size))
            proc = data['action']
            key = self.headers.get('Authorization','')
            expire()
            with lock:
                if proc=='Logout':
                    sessions.pop(key,None)
                    return self.send(200,[])
                if proc=='Guest':
                    proc='Login'
                    data={'Username':'guest1','Password':os.environ['SRMS_GUEST']}
                    guest=True
                else:
                    guest=False
                if proc=='Login':
                    auth = field(data,'Username'),field(data,'Password')
                elif key in sessions:
                    _,auth,previous = sessions[key]
                else:
                    return self.send(401,{'error':'Please sign in again.'})
            with closing(pyodbc.connect(connection,timeout=5,autocommit=True)) as db:
                db.timeout = 12
                user = run(db,'Login',auth,{})[0]
                if guest and user['Role']!='Guest':
                    return self.send(403,{'error':'Guest access unavailable.'})
                if proc=='Login':
                    key = secrets.token_urlsafe(32)
                    with lock:
                        sessions[key] = time.monotonic()+900,auth,user
                    return self.send(200,dict(user,Username=auth[0],token=key))
                if previous!=user:
                    with lock:
                        sessions.pop(key,None)
                    return self.send(401,{'error':'Access changed. Please sign in again.'})
                if proc not in actions or user['Role'] not in actions[proc][0]:
                    return self.send(403,{'error':'Access denied.'})
                with lock:
                    if key not in sessions:
                        return self.send(401,{'error':'Please sign in again.'})
                    sessions[key] = time.monotonic()+900,auth,user
                self.send(200,run(db,proc,auth,data))
        except (KeyError,ValueError,TypeError,IndexError):
            self.send(400,{'error':'Check the required fields and try again.'})
        except pyodbc.Error as e:
            msg = str(e)
            match = re.search(r'\[SQL Server\]([^\r\n\[]+?) \(500\d\d\)',msg)
            error = match[1] if match else 'Could not complete this operation. Check the record and try again.'
            if e.args[0].startswith(('08','IM','HYT')) or '4060' in msg:
                error = 'Cannot connect to SRMS. Check SQL Server and Windows permissions.'
            if 'Invalid username or password' in msg:
                time.sleep(.6)
                return self.send(401,{'error':'Invalid username or password.'})
            self.send(400,{'error':error})

class LocalServer(ThreadingHTTPServer):
    def service_actions(self):
        expire()

if __name__=='__main__':
    with LocalServer(('127.0.0.1',int(os.getenv('SRMS_PORT','0'))),Portal) as http:
        host = '127.0.0.1:'+str(http.server_port)
        url = 'http://'+host
        print('SRMS running at',url,'  |  Ctrl+C to exit',flush=True)
        if not os.getenv('SRMS_HEADLESS'):
            webbrowser.open(url)
        try:
            http.serve_forever()
        except KeyboardInterrupt:
            pass
