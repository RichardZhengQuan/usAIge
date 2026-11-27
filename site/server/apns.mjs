import { connect } from "node:http2";

// The worker supplies only its fixed Apple origins. Keep provider connections open across uploads.
export function createAPNsTransport({ logger, openSession = connect }) {
  const sessions = new Map();

  function sessionFor(origin) {
    let session = sessions.get(origin);
    if (session && !session.closed && !session.destroyed) return session;
    session = openSession(origin);
    sessions.set(origin, session);
    const forget = () => {
      if (sessions.get(origin) === session) sessions.delete(origin);
    };
    session.on("error", forget);
    session.on("close", forget);
    session.on("goaway", () => { forget(); session.close(); });
    return session;
  }

  return {
    async send(url, init) {
      const { origin, pathname } = new URL(url);
      const stream = sessionFor(origin).request({ ...init.headers, ":method": "POST", ":path": pathname });
      const response = new Promise((resolve, reject) => {
        let status;
        const chunks = [];
        stream.on("response", headers => { status = headers[":status"]; });
        stream.on("data", chunk => chunks.push(chunk));
        stream.on("error", reject);
        stream.on("end", () => {
          if (!status) return reject(new Error("Missing APNs response"));
          logger(`relay_apns_${init.headers["apns-push-type"]}_${status}`);
          resolve(new Response(chunks.length ? Buffer.concat(chunks) : null, { status }));
        });
        stream.on("close", () => reject(new Error("APNs stream closed before completion")));
      });
      const timeout = setTimeout(() => stream.destroy(new Error("APNs response timed out")), 10_000);
      try {
        stream.end(init.body);
        return await response;
      } finally {
        clearTimeout(timeout);
      }
    },
    close() {
      for (const session of sessions.values()) session.destroy();
      sessions.clear();
    },
  };
}
