// The flows behind <FlowStage flow="…" />. One step per click.
// Error texts and numbers are real (2026-12-12, OpenSSL 3.5.5, i7-12800H): CSR checks with `openssl req -verify`,
// speeds with `openssl speed`. The name-constraint error is from the lab (see replays.ts, certmanager).
// The Diffie-Hellman numbers are the usual toy example: p = 23, g = 5, a = 6, b = 15.

type Kind = 'adm' | 'srv' | 'ca' | 'ses' | 'evil2' | 'ok' | 'no' | 'data' | 'enc' | 'bad'
export interface Flow {
  intro: string
  actors: { id: string; ic: string; name: string; evil?: boolean }[]
  holds: { who: string; text: string; kind: Kind; from: number; to?: number; secret?: boolean }[]
  steps: { title: string; text: string; mood?: 'good' | 'bad'; moves?: { from: string; to: string; text: string; kind: Kind }[] }[]
}

export const flows: Record<string, Flow> = {
  // ------------------------------------------------------------------ one shared key
  symmetric: {
    intro: 'Symmetric = one key. The same key locks and unlocks.',
    actors: [
      { id: 'alice', ic: '👩', name: 'Alice' },
      { id: 'eve', ic: '🕵️', name: 'Eve, on the network', evil: true },
      { id: 'bob', ic: '🧔', name: 'Bob' },
    ],
    holds: [
      { who: 'alice', text: '🔑 shared key', kind: 'ses', from: 1, to: 4, secret: true },
      { who: 'bob', text: '🔑 shared key (same!)', kind: 'ses', from: 1, to: 4, secret: true },
      { who: 'eve', text: 'sees x9#Qa!7f… (noise)', kind: 'data', from: 2, to: 2 },
      { who: 'bob', text: 'reads "hello Bob"', kind: 'ok', from: 2, to: 2 },
      { who: 'eve', text: '🔑 copy of the shared key', kind: 'evil2', from: 3, to: 4, secret: true },
      { who: 'eve', text: 'reads "hello Bob"', kind: 'no', from: 4, to: 4 },
      { who: 'bob', text: '🔑 Bob private', kind: 'srv', from: 5, secret: true },
      { who: 'bob', text: '🔓 Bob public', kind: 'srv', from: 5 },
      { who: 'alice', text: '🔓 Bob public', kind: 'srv', from: 5 },
      { who: 'eve', text: '🔓 Bob public (useless to her)', kind: 'srv', from: 5 },
    ],
    steps: [
      { title: 'One key for both sides', text: 'Very fast: AES-256-GCM encrypts about 6 GB per second on one core of this laptop. All bulk data in TLS uses a symmetric key.' },
      { title: 'It works, if both have the key', text: 'Alice locks, Bob unlocks with the same key. Eve sees only noise.', mood: 'good', moves: [{ from: 'alice', to: 'bob', text: '🔒 x9#Qa!7f…', kind: 'enc' }] },
      { title: 'But how did Bob get the key?', text: 'Alice has to send it first. Eve is on the same network, and copies it.', mood: 'bad', moves: [{ from: 'alice', to: 'bob', text: '🔑 shared key, in clear text', kind: 'bad' }] },
      { title: 'Now the encryption is worth nothing', text: 'Eve opens every message. This is the key distribution problem.', mood: 'bad', moves: [{ from: 'alice', to: 'bob', text: '🔒 x9#Qa!7f…', kind: 'enc' }] },
      { title: 'Asymmetric solves the start, symmetric does the work', text: 'A public key can travel in the open. But it is slow: about 2,100 RSA-2048 private-key operations per second. So use asymmetric once, to agree on a shared key, then symmetric for the data.', mood: 'good', moves: [{ from: 'bob', to: 'alice', text: '🔓 Bob public', kind: 'srv' }] },
    ],
  },

  // ------------------------------------------------------------------ TLS 1.2 RSA key exchange
  rsakx: {
    intro: 'The classic way, as in most beginner drawings: lock the session key with the server\'s public key.',
    actors: [
      { id: 'user', ic: '💻', name: 'Browser' },
      { id: 'eve', ic: '🕵️', name: 'Eve, recording', evil: true },
      { id: 'srv', ic: '🖥', name: 'Web server' },
    ],
    holds: [
      { who: 'srv', text: '🔑 server private', kind: 'srv', from: 0, secret: true },
      { who: 'srv', text: '🔓 server public', kind: 'srv', from: 0 },
      { who: 'user', text: '🔓 server public (in the cert)', kind: 'srv', from: 1 },
      { who: 'eve', text: '🔓 server public', kind: 'srv', from: 1 },
      { who: 'user', text: '🔑 session key', kind: 'ses', from: 2, to: 5, secret: true },
      { who: 'eve', text: '📼 🔒[ session key ]', kind: 'data', from: 3 },
      { who: 'srv', text: '🔑 session key', kind: 'ses', from: 4, to: 5, secret: true },
      { who: 'eve', text: '📼 🔒 all the data', kind: 'data', from: 5 },
      { who: 'eve', text: '🔑 server private (stolen)', kind: 'evil2', from: 6, secret: true },
      { who: 'eve', text: 'opens the old recording', kind: 'no', from: 6 },
    ],
    steps: [
      { title: 'The server sends its certificate', text: 'It contains the server\'s public key. Everybody may see it.', moves: [{ from: 'srv', to: 'user', text: '📄 cert + 🔓 server public', kind: 'srv' }] },
      { title: 'The browser invents a session key', text: 'A random symmetric key, only for this connection.' },
      { title: 'It locks the session key with 🔓 server public', text: 'Eve can copy the locked package. She cannot open it.', moves: [{ from: 'user', to: 'srv', text: '🔒[ session key ]', kind: 'enc' }] },
      { title: 'Only 🔑 server private opens it', text: 'Now both sides have the same symmetric key, and nobody sent it in clear text.', mood: 'good' },
      { title: 'From here: fast symmetric encryption', text: 'Password, pages, files: all locked with the session key, in both directions.', mood: 'good', moves: [{ from: 'user', to: 'srv', text: '🔒 GET /login', kind: 'ses' }, { from: 'srv', to: 'user', text: '🔒 200 OK', kind: 'ses' }] },
      { title: 'One year later, the server key is stolen', text: 'Eve opens the old recording: first the session key, then all the data. For this reason TLS 1.3 removed this method. Next slide: the modern way.', mood: 'bad' },
    ],
  },

  // ------------------------------------------------------------------ TLS 1.3 ECDHE
  ecdhe: {
    intro: 'The modern way (TLS 1.3): nobody sends the session key, not even locked. Toy numbers: p = 23, g = 5.',
    actors: [
      { id: 'user', ic: '💻', name: 'Browser' },
      { id: 'eve', ic: '🕵️', name: 'Eve, recording', evil: true },
      { id: 'srv', ic: '🖥', name: 'Web server' },
    ],
    holds: [
      { who: 'srv', text: '🔑 server private', kind: 'srv', from: 0, secret: true },
      { who: 'user', text: '🎲 a = 6', kind: 'adm', from: 1, to: 4, secret: true },
      { who: 'srv', text: '🎲 b = 15', kind: 'ca', from: 1, to: 4, secret: true },
      { who: 'user', text: 'B = 19', kind: 'ca', from: 2, to: 4 },
      { who: 'srv', text: 'A = 8', kind: 'adm', from: 2, to: 4 },
      { who: 'eve', text: 'A = 8 and B = 19', kind: 'data', from: 2 },
      { who: 'user', text: '🔑 19⁶ mod 23 = 2', kind: 'ses', from: 3, to: 4, secret: true },
      { who: 'srv', text: '🔑 8¹⁵ mod 23 = 2', kind: 'ses', from: 3, to: 4, secret: true },
      { who: 'eve', text: 'needs a or b: not on the wire', kind: 'data', from: 3, to: 4 },
      { who: 'user', text: '✓ it really is the server', kind: 'ok', from: 4 },
      { who: 'eve', text: '🔑 server private (stolen)', kind: 'evil2', from: 5, secret: true },
      { who: 'eve', text: 'the recording stays closed', kind: 'ok', from: 5 },
    ],
    steps: [
      { title: 'Each side invents a secret number', text: 'New for every connection. It never leaves its owner.' },
      { title: 'Each side sends only a "half"', text: 'A = 5⁶ mod 23 = 8, and B = 5¹⁵ mod 23 = 19. Eve sees both halves.', moves: [{ from: 'user', to: 'srv', text: 'A = 8', kind: 'adm' }, { from: 'srv', to: 'user', text: 'B = 19', kind: 'ca' }] },
      { title: 'Own secret + other half = the same key', text: 'Both get 2. Eve would have to compute a from A: easy with toy numbers, not feasible with real ones (X25519).', mood: 'good' },
      { title: 'The server signs the handshake with 🔑 server private', text: 'This is what the server key is for in TLS 1.3: it proves who sent the half. It encrypts nothing.', mood: 'good', moves: [{ from: 'srv', to: 'user', text: '📄 cert + ✍️ signature', kind: 'srv' }] },
      { title: 'Random numbers and session key are deleted', text: 'One year later Eve steals the server key. It opens nothing: the session key was never sent. This is forward secrecy.', mood: 'good' },
    ],
  },

  // ------------------------------------------------------------------ man in the middle
  mitm: {
    intro: 'Encryption alone is not enough. Encrypted to whom?',
    actors: [
      { id: 'user', ic: '💻', name: 'Browser' },
      { id: 'mal', ic: '😈', name: 'Mallory, in the middle', evil: true },
      { id: 'srv', ic: '🖥', name: 'Web server' },
    ],
    holds: [
      { who: 'srv', text: '🔑 server private', kind: 'srv', from: 0, secret: true },
      { who: 'user', text: '🔑 key 1 (with Mallory!)', kind: 'evil2', from: 1, to: 2, secret: true },
      { who: 'mal', text: '🔑 key 1', kind: 'evil2', from: 1, to: 2, secret: true },
      { who: 'mal', text: '🔑 key 2', kind: 'ses', from: 1, to: 2, secret: true },
      { who: 'srv', text: '🔑 key 2 (with Mallory!)', kind: 'ses', from: 1, to: 2, secret: true },
      { who: 'mal', text: 'reads "password=1234"', kind: 'no', from: 2, to: 2 },
      { who: 'user', text: '🏛 trust store: 🔓 real CA', kind: 'ca', from: 3 },
      { who: 'srv', text: '📄 cert, signed by the real CA', kind: 'ca', from: 3 },
      { who: 'mal', text: '📄 copy of the server\'s cert', kind: 'ca', from: 3, to: 3 },
      { who: 'mal', text: 'no 🔑 server private', kind: 'no', from: 3, to: 3 },
      { who: 'user', text: '✗ decrypt_error', kind: 'no', from: 3, to: 3 },
      { who: 'mal', text: '📄 own cert, own signature', kind: 'evil2', from: 4, to: 4 },
      { who: 'user', text: '✗ self-signed certificate (18)', kind: 'no', from: 4, to: 4 },
      { who: 'user', text: '🏛 trust store: + 🔓 Mallory CA', kind: 'evil2', from: 5 },
      { who: 'mal', text: '📄 cert from Mallory CA', kind: 'evil2', from: 5 },
      { who: 'mal', text: 'reads everything again', kind: 'no', from: 5 },
    ],
    steps: [
      { title: 'No certificates: Mallory makes two connections', text: 'The browser agrees on a key with Mallory. Mallory agrees on another key with the server. Nobody notices.', mood: 'bad', moves: [{ from: 'mal', to: 'user', text: '"I am the server"', kind: 'bad' }, { from: 'mal', to: 'srv', text: '"I am the browser"', kind: 'bad' }] },
      { title: 'Mallory opens, reads, and locks again', text: 'Both sides see encrypted traffic. It is only encrypted to the wrong person.', mood: 'bad', moves: [{ from: 'user', to: 'mal', text: '🔒¹ password=1234', kind: 'enc' }, { from: 'mal', to: 'srv', text: '🔒² password=1234', kind: 'enc' }] },
      { title: 'With certificates: Mallory shows the real cert', text: 'Easy, it is public. But Mallory must also sign the handshake with the server\'s private key, and cannot. The browser stops.', mood: 'good', moves: [{ from: 'mal', to: 'user', text: '📄 real cert + ✍️ wrong', kind: 'bad' }] },
      { title: 'Mallory makes a certificate with the same name', text: 'Now the signature fits the key. But no CA in the browser\'s trust store signed this cert. The browser stops again.', mood: 'good', moves: [{ from: 'mal', to: 'user', text: '📄 home-made cert', kind: 'bad' }] },
      { title: 'One thing still helps Mallory: your trust store', text: 'If the attacker\'s CA gets in there, every check passes. Company TLS inspection proxies work exactly like this. So control who can add a CA.', mood: 'bad', moves: [{ from: 'mal', to: 'user', text: '📄 cert from "trusted" Mallory CA', kind: 'bad' }] },
    ],
  },

  // ------------------------------------------------------------------ the CSR and the CA's decision
  csr: {
    intro: 'Before it signs, the CA decides. Five requests arrive.',
    actors: [
      { id: 'req', ic: '🖥', name: 'Requester' },
      { id: 'ca', ic: '🏛', name: 'Certificate Authority' },
      { id: 'cli', ic: '💻', name: 'Client' },
    ],
    holds: [
      { who: 'req', text: '🔑 server private (stays here)', kind: 'srv', from: 1, secret: true },
      { who: 'ca', text: '🔑 CA private', kind: 'ca', from: 0, secret: true },
      { who: 'cli', text: '🏛 trust store: 🔓 root', kind: 'ca', from: 0 },
      { who: 'ca', text: '✓ self-signature verify OK', kind: 'ok', from: 1, to: 1 },
      { who: 'ca', text: '✓ the name is proven', kind: 'ok', from: 1, to: 1 },
      { who: 'req', text: '📄 cert for app.pki.lab', kind: 'ca', from: 1, to: 1 },
      { who: 'ca', text: '✗ self-signature verify failure', kind: 'no', from: 2, to: 2 },
      { who: 'ca', text: '✓ self-signature verify OK', kind: 'ok', from: 3, to: 3 },
      { who: 'ca', text: '✗ the challenge fails', kind: 'no', from: 3, to: 3 },
      { who: 'ca', text: '📋 policy: CA:FALSE, serverAuth', kind: 'ca', from: 4, to: 4 },
      { who: 'req', text: '📄 cert with CA:FALSE', kind: 'ca', from: 4, to: 4 },
      { who: 'ca', text: '😴 signs without checking', kind: 'no', from: 5, to: 5 },
      { who: 'req', text: '📄 cert for www.google.com', kind: 'evil2', from: 5, to: 5 },
      { who: 'cli', text: '✗ not permitted by any constraint', kind: 'no', from: 5, to: 5 },
    ],
    steps: [
      { title: 'A good request', text: 'The CSR holds the name and the public key, and is signed with the requester\'s own private key. That proves: "I have the private key". The key itself is not sent.', mood: 'good', moves: [{ from: 'req', to: 'ca', text: 'CSR: app.pki.lab + 🔓 + ✍️', kind: 'srv' }, { from: 'ca', to: 'req', text: '📄 signed cert', kind: 'ca' }] },
      { title: 'Somebody changed the name on the way', text: 'app became bad. The CSR\'s own signature no longer fits its contents. Refused.', mood: 'bad', moves: [{ from: 'req', to: 'ca', text: 'CSR: bad.pki.lab + 🔓 + ✍️', kind: 'bad' }] },
      { title: 'A correct CSR for a name that is not yours', text: 'The signature is fine, but it only proves the key. The CA must also check the name: an ACME challenge, a Kubernetes rule, or a person. Refused.', mood: 'bad', moves: [{ from: 'req', to: 'ca', text: 'CSR: www.google.com + 🔓 + ✍️', kind: 'bad' }] },
      { title: 'A greedy request: "make me a CA too"', text: 'The CSR asks for CA:TRUE. A CSR is only a wish: the CA\'s policy decides what goes into the certificate.', mood: 'good', moves: [{ from: 'req', to: 'ca', text: 'CSR: app.pki.lab, CA:TRUE', kind: 'bad' }, { from: 'ca', to: 'req', text: '📄 cert, CA:FALSE', kind: 'ca' }] },
      { title: 'The CA makes a mistake', text: 'It signs www.google.com. The signature is perfect, and the client still refuses: the CA\'s own certificate only allows names in the lab. This is a name constraint.', mood: 'good', moves: [{ from: 'req', to: 'cli', text: '📄 www.google.com, signed by our CA', kind: 'bad' }] },
    ],
  },

  // ------------------------------------------------------------------ all keys in one picture
  keymap: {
    intro: 'Three key pairs and one session key. Each has one owner and one job.',
    actors: [
      { id: 'adm', ic: '🧑‍🔧', name: 'Admin' },
      { id: 'srv', ic: '🖥', name: 'Web server' },
      { id: 'ca', ic: '🏛', name: 'CA' },
      { id: 'user', ic: '💻', name: 'User' },
    ],
    holds: [
      { who: 'adm', text: '🔑 SSH private', kind: 'adm', from: 1, secret: true },
      { who: 'srv', text: '🔓 admin\'s SSH public', kind: 'adm', from: 1 },
      { who: 'srv', text: '🔑 server private', kind: 'srv', from: 2, secret: true },
      { who: 'srv', text: '🔓 server public', kind: 'srv', from: 2 },
      { who: 'ca', text: '🔑 CA private', kind: 'ca', from: 3, secret: true },
      { who: 'ca', text: '🔓 CA public', kind: 'ca', from: 3 },
      { who: 'user', text: '🔓 CA public (trust store)', kind: 'ca', from: 3 },
      { who: 'ca', text: 'CSR: name + 🔓 server', kind: 'srv', from: 4, to: 4 },
      { who: 'srv', text: '📄 cert = 🔓 server + ✍️ CA', kind: 'ca', from: 5 },
      { who: 'user', text: '📄 cert: ✓ checked', kind: 'ok', from: 6 },
      { who: 'user', text: '🔑 session key', kind: 'ses', from: 7, secret: true },
      { who: 'srv', text: '🔑 session key', kind: 'ses', from: 7, secret: true },
    ],
    steps: [
      { title: 'Pair 1: the admin\'s SSH key', text: 'The public half sits on the server (authorized_keys), the private half with the admin. It is only for login. It has nothing to do with HTTPS.', moves: [{ from: 'adm', to: 'srv', text: '🔓 SSH public', kind: 'adm' }] },
      { title: 'Pair 2: the web server\'s key', text: 'Made on the server. The private half never leaves it.' },
      { title: 'Pair 3: the CA\'s key', text: 'The private half signs. The public half came to the user long ago, with the browser or the operating system.', moves: [{ from: 'ca', to: 'user', text: '🔓 CA public', kind: 'ca' }] },
      { title: 'The server asks for a certificate', text: 'The CSR holds its name and its public key. Not its private key.', moves: [{ from: 'srv', to: 'ca', text: 'CSR + 🔓 server', kind: 'srv' }] },
      { title: 'The CA signs with 🔑 CA private', text: 'The certificate is the server\'s public key, plus the name, plus the CA\'s signature.', moves: [{ from: 'ca', to: 'srv', text: '📄 cert', kind: 'ca' }] },
      { title: 'The user checks with 🔓 CA public', text: 'The user never talks to the CA here. The public key in the trust store is enough.', mood: 'good', moves: [{ from: 'srv', to: 'user', text: '📄 cert', kind: 'ca' }] },
      { title: 'Both agree on a symmetric session key', text: 'The key pairs have done their job. All data now uses this one fast key, and it is thrown away at the end.', mood: 'good', moves: [{ from: 'user', to: 'srv', text: '🔒 data', kind: 'ses' }, { from: 'srv', to: 'user', text: '🔒 data', kind: 'ses' }] },
    ],
  },
}
