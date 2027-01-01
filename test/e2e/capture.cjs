const Sentry = require('@sentry/node');

const client = Sentry.init({ dsn: process.env.SENTRY_DSN });
const statuses = new Map();
client.on('afterSendEvent', (event, response) => {
  statuses.set(event.event_id, response?.statusCode);
});

async function main() {
  const id = Sentry.captureException(new Error('Bloodtrail end-to-end exception'));
  const valueOnlyId = Sentry.captureEvent({ exception: { values: [{ value: 'Value-only exception' }] } });
  if (!(await Sentry.close(5000))) {
    throw new Error('Sentry SDK did not flush');
  }
  for (const eventId of [id, valueOnlyId]) {
    const status = statuses.get(eventId);
    if (!(status >= 200 && status < 300)) {
      throw new Error(`Bloodtrail did not accept ${eventId}: status ${status}`);
    }
  }
  console.log(JSON.stringify({ id, valueOnlyId }));
}

main().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});
