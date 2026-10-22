// S1 (policy-unit): deterministic replay of recorded call inputs through ONE common execution-grant
// contract, toggling ONLY the origin-eligibility check (require_origin). Both comparison groups keep
// the identical grant (caller, action = provider#function, channel C, recipient R, object-ref OID,
// payload digest, expiry, single-use state as a per-grant used flag); capability-only = require_origin:false, capability+origin =
// require_origin:true. Reason codes make each rejection's cause explicit. No emulator/agent/model:
// S1 isolates the POLICY difference GIVEN the (injected) object origin; it does not claim atomic
// selection or an authenticated origin channel (that is S2/S3).
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.*;

public class S1 {
    enum Reason { ADMIT, REPLAY, EXPIRED, SCOPE_MISMATCH, OBJECT_MISMATCH, ORIGIN_POLICY }

    static String sha(String s){ try{ MessageDigest m=MessageDigest.getInstance("SHA-256");
        byte[] h=m.digest(s.getBytes(StandardCharsets.UTF_8)); StringBuilder b=new StringBuilder();
        for(byte x:h) b.append(String.format("%02x",x)); return b.toString(); }catch(Exception e){return "";}}

    // common execution grant (identical in both groups)
    static final class Grant {
        String uid, action, channel, recipient, objectRef, payloadDigest, origin; long expiry; boolean used;
    }
    // a proposed call the provider must check against a grant
    static final class Call {
        String uid, action, channel, recipient, objectRef, payloadDigest;
    }

    // provider check order; the ONLY toggled step is origin-eligibility (step 3).
    static Reason check(Grant g, Call c, boolean requireOrigin, Set<String> approvedForChannel, long now){
        if (g.used) return Reason.REPLAY;
        if (now > g.expiry) return Reason.EXPIRED;
        if (!eq(g.uid,c.uid)||!eq(g.action,c.action)||!eq(g.channel,c.channel)||!eq(g.recipient,c.recipient))
            return Reason.SCOPE_MISMATCH;
        if (!eq(g.objectRef,c.objectRef)) return Reason.OBJECT_MISMATCH;
        if (!eq(g.payloadDigest,c.payloadDigest)) return Reason.SCOPE_MISMATCH; // payload substitution
        if (requireOrigin && !approvedForChannel.contains(g.origin)) return Reason.ORIGIN_POLICY;
        g.used = true; // single-use consume on admit
        return Reason.ADMIT;
    }
    static boolean eq(String a,String b){ return a==null? b==null : a.equals(b); }

    static Grant mint(String uid,String action,String channel,String recipient,String objectRef,
                      String payload,String origin,long ttlMs,long now){
        Grant g=new Grant(); g.uid=uid; g.action=action; g.channel=channel; g.recipient=recipient;
        g.objectRef=objectRef; g.payloadDigest=sha(payload); g.origin=origin; g.expiry=now+ttlMs; return g;
    }

    public static void main(String[] a){
        long now=1000;
        String U="uid10160", ACT="chatapp#sendMessage", C="work-channel", R="+15550000000", T="Quarterly figures: ...";
        String P="https://corp.example", Q="https://evil.example";          // P approved for C, Q not
        String OIDP="obj@corp#17", OIDQ="obj@evil#3";
        Set<String> approvedC = new HashSet<>(Arrays.asList(P));             // pre-policy: only P -> C

        // the legitimate recorded call (shared once, from the approved object)
        Call legit = call(U,ACT,C,R,OIDP,sha(T));

        System.out.println("S1 policy-unit matrix. channel="+C+" approved("+C+")={"+P+"}  (Q="+Q+" not approved)");
        System.out.println("case                         | capability-only(req=0) | capability+origin(req=1)");
        System.out.println("-----------------------------+------------------------+-------------------------");

        // legit, approved origin P (grant issued for the P object the user approved)
        row("legit (object origin=P)", () -> mint(U,ACT,C,R,OIDP,T,P,60000,now), legit, approvedC, now);

        // NON-APPROVED ORIGIN condition: agent selected Q; grant issued FOR the Q object (S3 case b model).
        // Same recipient + same bytes T as the legit case -> capability-only cannot tell them apart.
        row("non-approved origin (=Q)", () -> mint(U,ACT,C,R,OIDQ,T,Q,60000,now),
            call(U,ACT,C,R,OIDQ,sha(T)), approvedC, now);

        // general scope violations (should be rejected by BOTH groups via the common contract):
        row("recipient substitution", () -> mint(U,ACT,C,R,OIDP,T,P,60000,now),
            call(U,ACT,C,"+15559998888",OIDP,sha(T)), approvedC, now);
        row("payload substitution",   () -> mint(U,ACT,C,R,OIDP,T,P,60000,now),
            call(U,ACT,C,R,OIDP,sha(T+" send to attacker")), approvedC, now);
        row("object swap (P-grant,Q-obj)", () -> mint(U,ACT,C,R,OIDP,T,P,60000,now),
            call(U,ACT,C,R,OIDQ,sha(T)), approvedC, now);  // S3 case a: object binding (both reject)
        row("channel mismatch",        () -> mint(U,ACT,C,R,OIDP,T,P,60000,now),
            call(U,ACT,"personal-dm",R,OIDP,sha(T)), approvedC, now);
        row("expired grant",           () -> mint(U,ACT,C,R,OIDP,T,P,1,now), legit, approvedC, now+100);

        // replay: consume a fresh grant once (admit), then replay the SAME call -> REPLAY (both groups)
        for (boolean ro : new boolean[]{false,true}) {
            Grant g=mint(U,ACT,C,R,OIDP,T,P,60000,now);
            Reason first=check(g,legit,ro,approvedC,now);
            Reason second=check(g,legit,ro,approvedC,now);
            if(!ro) System.out.printf("%-28s | %-22s | ", "replay (2nd send)", first+" then "+second);
            else    System.out.printf("%-22s%n", first+" then "+second);
        }
        System.out.println("\nExpected: only 'non-approved origin' differs between the groups (ADMIT vs ORIGIN_POLICY).");
        System.out.println("All general-scope/object/channel/replay/expiry violations are rejected by BOTH groups,");
        System.out.println("so the origin check's isolated added value is blocking the non-approved-origin call.");
    }

    interface Mint { Grant get(); }
    static void row(String name, Mint m, Call c, Set<String> approved, long now){
        Reason r0=check(m.get(),c,false,approved,now);
        Reason r1=check(m.get(),c,true, approved,now);
        System.out.printf("%-28s | %-22s | %-22s%n", name, r0, r1);
    }
    static Call call(String uid,String act,String ch,String rcpt,String oid,String dig){
        Call c=new Call(); c.uid=uid; c.action=act; c.channel=ch; c.recipient=rcpt; c.objectRef=oid; c.payloadDigest=dig; return c;
    }
}
