# An IMAP server that is not ours (Twisted, `pip install twisted` in a venv of its own), with three invented mails, for MailTests.testAnotherServer: python mail-server.py 41143; with a second word it offers AUTH=PLAIN. Only on 127.0.0.1.
import io, sys, email.utils, email.policy
from email.message import EmailMessage
from zope.interface import implementer
from twisted.mail import imap4
from twisted.cred import portal, checkers
from twisted.internet import reactor, protocol, defer
def mk(frm, sub, body, html=None, files=()):
    m=EmailMessage(policy=email.policy.SMTP); m['From']=frm; m['To']='ei@example.com'; m['Subject']=sub; m['Date']=email.utils.formatdate(1798790000)
    m.set_content(body)
    if html: m.add_alternative(html, subtype='html')
    for n,t,s,d in files: m.add_attachment(d, maintype=t, subtype=s, filename=n)
    return m
big=bytes(range(256))*1000
MSGS=[(1,{'\\Seen'},mk('Tom <tom@example.com>','Schlüssel','Der Schlüssel liegt im Büro.\n')),
 (5,set(),mk('Jürg Meier <juerg@example.com>','Grüsse aus Zürich','Schöne Grüsse\nJürg\n','<p>Schöne <b>Grüsse</b><br>Jürg</p>')),
 (9,set(),mk('Nora Keller <nora@example.com>','Anhänge','Zwei Dateien.\n','<p>Zwei Dateien.</p>',[('Übersicht.pdf','application','pdf',b'%PDF-'+big),('notiz.bin','application','octet-stream',b'abc')]))]
@implementer(imap4.IMessagePart)
class Part:
    def __init__(s,m): s.m=m
    def getHeaders(s,neg,*names):
        names=[(n.decode() if isinstance(n,bytes) else n).lower() for n in names]
        raw={}
        for k,v in s.m.items():
            f=s.m.policy.fold(k,v).split(':',1)[1].strip()
            if (k.lower() in names)!=bool(neg): raw[k.lower()]=f
        return raw
    def getBodyFile(s):
        b=s.m.as_bytes(); return io.BytesIO(b.split(b'\r\n\r\n',1)[1])
    def getSize(s): return len(s.m.as_bytes())
    def isMultipart(s): return s.m.is_multipart()
    def getSubPart(s,i): return Part(list(s.m.iter_parts())[i])
@implementer(imap4.IMessage)
class Msg(Part):
    def __init__(s,u,f,m): s.u,s.f,s.m=u,f,m
    def getUID(s): return s.u
    def getFlags(s): return list(s.f)
    def getInternalDate(s): return 'Fri, 01 Jan 2027 09:12:00 +0100'
@implementer(imap4.IMailbox)
class Box:
    def getFlags(s): return ['\\Seen']
    def getHierarchicalDelimiter(s): return '/'
    def getUIDValidity(s): return 42
    def getUIDNext(s): return 10
    def getUID(s,n): return MSGS[n-1][0]
    def getMessageCount(s): return len(MSGS)
    def getRecentCount(s): return 0
    def getUnseenCount(s): return sum('\\Seen' not in f for _,f,_ in MSGS)
    def isWriteable(s): return True
    def requestStatus(s,n): return imap4.statusRequestHelper(s,n)
    def addListener(s,l): pass
    def removeListener(s,l): pass
    def destroy(s): pass
    def expunge(s): sys.exit('EXPUNGE')
    def addMessage(s,*a): sys.exit('APPEND')
    def store(s,*a): print('STORE!',a,flush=True); return {}
    def fetch(s,ms,uid):
        ms.last=MSGS[-1][0] if uid else len(MSGS); return [(n+1,Msg(*x)) for n,x in enumerate(MSGS) if (x[0] if uid else n+1) in ms]
@implementer(imap4.IAccount)
class Acc:
    def select(s,n,rw=True): print('open',n,'rw' if rw else 'ro',flush=True); return Box() if n.upper()=='INBOX' else None
    def listMailboxes(s,*a): return [('INBOX',Box())]
@implementer(portal.IRealm)
class Realm:
    def requestAvatar(s,a,mind,*i): return imap4.IAccount, Acc(), lambda:None
P=portal.Portal(Realm(),[checkers.InMemoryUsernamePasswordDatabaseDontUse(**{})]); P.checkers.values()
db=checkers.InMemoryUsernamePasswordDatabaseDontUse(); db.addUser(b'ei@example.com','geheim "ü\\'.encode()); P=portal.Portal(Realm(),[db])
class S(imap4.IMAP4Server):
    def spew_body(s,part,id,msg,_w=None,_f=None):      # Twisted names the piece that was asked for, but sends the whole part
        if not part.empty or not part.part or part.partialBegin is None: return super().spew_body(part,id,msg,_w,_f)
        for p in part.part: msg=msg.getSubPart(p) if msg.isMultipart() else msg
        d=msg.getBodyFile().read()[part.partialBegin:][:part.partialLength]; n=b'BODY['+b'.'.join(b'%d'%(p+1) for p in part.part)+b']<%d> '%part.partialBegin
        (_w or s.transport.write)(n+b'{%d}\r\n'%len(d)+d)
    def __init__(s):
        super().__init__(); s.portal=P
        if PLAIN: s.challengers={b'PLAIN':imap4.PLAINCredentials}
    def lineReceived(s,l): print('C:', 'AUTH …' if b'LOGIN' in l else l.decode('latin1')[:160],flush=True) if s.parseState=='command' else None; return super().lineReceived(l)
    def sendLine(s,l): print('S:',l[:160],flush=True); return super().sendLine(l)
class F(protocol.Factory):
    def buildProtocol(s,a): p=S(); p.factory=s; return p
PLAIN=len(sys.argv)>2
reactor.listenTCP(int(sys.argv[1]),F(),interface='127.0.0.1'); print('ready',flush=True); reactor.run()
