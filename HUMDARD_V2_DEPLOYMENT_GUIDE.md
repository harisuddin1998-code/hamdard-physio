# Humdard 2.0 Deployment Guide

1. Review the commit and run the SQL lifecycle suite in staging.
2. Inject production secrets through the hosting secret manager; never commit `.env` or backup keys.
3. Confirm `PUBLIC_URL` is HTTPS, OTP is WhatsApp-backed, payment account settings are real and backup encryption is enabled.
4. Use the hosting panel's **Fetch latest push & rebuild** action.
5. Verify `/healthz`, homepage, `/app/`, patient login and one synthetic booking.
6. Check logs for restart loops and run the rollback plan if health checks fail.

Deployment is manual by design. Do not apply a production migration without a database snapshot and a tested rollback/disable path.
