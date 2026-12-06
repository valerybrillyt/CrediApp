const fs = require('fs');
const path = require('path');

const raiz = path.join(__dirname, '..');
const dist = path.join(raiz, 'dist');

const copiar = [
  'package.json',
  'package-lock.json',
  '.env.example',
  'README.md',
  'src',
  'deploy',
];

function copiarRecursivo(desde, hacia) {
  const stat = fs.statSync(desde);
  if (stat.isDirectory()) {
    fs.mkdirSync(hacia, { recursive: true });
    for (const nombre of fs.readdirSync(desde)) {
      copiarRecursivo(path.join(desde, nombre), path.join(hacia, nombre));
    }
    return;
  }
  fs.mkdirSync(path.dirname(hacia), { recursive: true });
  if (/\.(js|json|md|txt|sh|service|example|env)$/.test(desde) || desde.endsWith('.env.example')) {
    const texto = fs.readFileSync(desde, 'utf8').replace(/\r\n/g, '\n');
    fs.writeFileSync(hacia, texto);
    return;
  }
  fs.copyFileSync(desde, hacia);
}

fs.rmSync(dist, { recursive: true, force: true });
fs.mkdirSync(dist, { recursive: true });

for (const relativo of copiar) {
  const origen = path.join(raiz, relativo);
  if (!fs.existsSync(origen)) {
    throw new Error(`Falta ${relativo}`);
  }
  copiarRecursivo(origen, path.join(dist, relativo));
}

const envOrigen = path.join(raiz, '.env');
const envDestino = path.join(dist, '.env');
if (fs.existsSync(envOrigen)) {
  fs.copyFileSync(envOrigen, envDestino);
} else {
  fs.copyFileSync(path.join(raiz, '.env.example'), envDestino);
}

let env = fs.readFileSync(envDestino, 'utf8');
env = env.replace(/^HOST=.*$/m, 'HOST=0.0.0.0');
if (!/^HOST=/m.test(env)) env = `HOST=0.0.0.0\n${env}`;
env = env.replace(/^PORT=.*$/m, 'PORT=4600');
if (!/^PORT=/m.test(env)) env = `${env.trim()}\nPORT=4600\n`;
fs.writeFileSync(envDestino, env.endsWith('\n') ? env : `${env}\n`);

fs.writeFileSync(
  path.join(dist, 'LEEME.txt'),
  [
    'CrediAPP api-identidad — paquete para Ubuntu, puerto 4600.',
    '',
    'En el servidor:',
    '  sudo bash deploy/install-ubuntu.sh',
    '',
    'Prueba:',
    '  curl http://127.0.0.1:4600/health',
    '',
  ].join('\n'),
);

console.log(dist);
