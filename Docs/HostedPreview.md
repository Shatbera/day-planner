# Hosted development preview

The private preview uses the existing **Day Planner Development** OpenAI project. It can run on a hosted service and on a physical iPhone without keeping the Mac on. This is personal testing access, not account authentication for a public app release.

## Railway dashboard setup

1. Sign in to Railway with GitHub. Create an empty project named **Day Planner**. Add an empty **development** environment and select it. Keep the default **production** environment unused until the public release is ready.
2. Once the backend source has been committed and pushed to GitHub, add a service from that repository and choose the branch containing the hosted backend changes.
3. Set the service root directory to **`/Backend`**. Railway can detect the `Dockerfile` there. It copies only the runtime server files, not env files or the iPhone app.
4. Add service variables privately in Railway:

| Variable | Value |
| --- | --- |
| `OPENAI_API_KEY` | The existing development project key, entered only into Railway's secret settings |
| `OPENAI_MODEL` | `gpt-6-luna` |
| `PLANNER_ACCESS_TOKEN` | A separately generated 40+ character random token using letters, digits, `_` or `-` |

The Docker image sets `NODE_ENV=production` and defaults `PORT=8080`. The server also honors a Railway-provided `PORT`. Do not put credentials in a Dockerfile or commit them. Keep the preview token in a password manager; it is separate from the OpenAI key.

5. Deploy the service. Hosted startup refuses to run without both server credentials.
6. Under Networking, generate a Railway public HTTPS domain, using the service's listening port. Configure the health check path as `/health` and use one replica for this private preview.
7. Check `https://YOUR-DOMAIN/health`: it should return `{"status":"ok"}`. Planning requests without preview access must return HTTP 401 before any model call.

The backend accepts up to six valid requests per minute, 100 per rolling day, and two simultaneous generations per server process. These counters are in memory and reset on a restart, so they are preview safeguards rather than a durable global spending limit. Keep hosting usage limits and OpenAI project spending controls in place. Public multi-user distribution needs individual authentication and persistent quotas in a later milestone.

## Connect the iPhone build

Set the public endpoint in the ignored `Config/Planner.local.xcconfig`:

```text
PLANNER_API_URL = https:/$()/YOUR-DOMAIN/v1/plan
```

The `$()` prevents xcconfig from treating `//` as a comment; the resulting Info.plist value is a normal HTTPS URL. This configuration contains no secret. Both app configurations inherit `Config/Planner.xcconfig`, and their explicit Debug/Release plists expand `PLANNER_API_URL` into the `PlannerAPIURL` key. With no hosted URL, the simulator continues to use the local backend and physical-device builds keep the feature hidden.

The owner's iPhone already has preview access saved from the earlier code-entry build. Install the updated app over that installation to retain its Keychain item. To exercise the hidden **Plan my day** flow from Xcode, set `DAY_PLANNER_ENABLE_AI_PLANNER=1` in the Debug scheme’s Run environment. The sheet uses the saved preview credential for requests to its configured backend. The credential is not included in the app bundle or synced to another device. The OpenAI API key never enters the iPhone app.

Revoke access by changing `PLANNER_ACCESS_TOKEN` in Railway and redeploying. The device must then be provisioned again through development tooling; the current UI cannot replace credentials or configure a new device. Before public distribution, implement automatic onboarding and individual access controls. Reusing this owner's saved Keychain item does not implement public App Store authentication.

## Verification

`node --test Backend/planner.test.mjs` includes unauthenticated/incorrect-token rejection before generation, alongside the scheduling and HTTP tests. The native service tests cover per-endpoint Keychain storage, replacement/removal, rejecting OpenAI keys as preview credentials, and authenticated request headers. Run Keychain tests in a signed simulator build; unsigned test hosts lack the required Keychain entitlement.

After deploying, `node --env-file=.env.local Backend/hosted-smoke.mjs https://YOUR-DOMAIN` makes one small synthetic request and checks that the returned plan includes the fixed class and both flexible tasks, preserves the evening, and succeeds through private preview authentication. Inspect the built app's `PlannerAPIURL` before installing; a build-setting declaration alone does not guarantee custom Info.plist keys are included.

No hosting account or service is created by adding these files. Deployment, the actual HTTPS URL, a successful hosted model request, and a signed device/TestFlight build must still be verified before calling the iPhone version ready.
