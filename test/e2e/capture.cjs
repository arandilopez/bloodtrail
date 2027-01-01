const Sentry = require('@sentry/node');

Sentry.init({ dsn: process.env.SENTRY_DSN });

async function main() {
  const id = Sentry.captureException(new Error('Bloodtrail end-to-end exception'));
  if (!(await Sentry.close(5000))) {
    throw new Error('Sentry SDK did not flush');
  }
  console.log(id);
}

main().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});
