const path = require('path');
require('dotenv').config({ path: path.join(__dirname, '..', '.env') });

const express = require('express');
const cors = require('cors');
const rateLimit = require('express-rate-limit');
const { apiKeyMiddleware } = require('./middleware/apiKey');
const identidadRouter = require('./routes/identidad');

const app = express();
const port = Number(process.env.PORT) || 4600;
const host = process.env.HOST || '0.0.0.0';

if (process.env.TRUST_PROXY === '1') {
  app.set('trust proxy', 1);
}

app.use(cors());
app.use(express.json());

app.get('/health', (_req, res) => {
  res.json({ ok: true, servicio: 'api-identidad' });
});

app.use(
  '/api/v1/identidad',
  rateLimit({
    windowMs: 60 * 1000,
    max: 60,
    standardHeaders: true,
    legacyHeaders: false,
    message: {
      encontrado: false,
      mensaje: 'Demasiadas consultas. Espera un momento e inténtalo de nuevo.',
    },
  }),
  apiKeyMiddleware,
  identidadRouter,
);

app.use((_req, res) => {
  res.status(404).json({ encontrado: false, mensaje: 'Ruta no encontrada' });
});

app.listen(port, host, () => {
  console.log(`api-identidad escuchando en http://${host}:${port}`);
});
