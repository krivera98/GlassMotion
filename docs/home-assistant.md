# Light switches with your own server (no cloud, no subscription)

The light switch widget can talk to **Home Assistant** on your home server instead of Tuya's cloud.
The Merkury bulbs are flashed with **OpenBeken**, open-source firmware, so they never talk to Tuya again.
They report to an **MQTT broker** (Mosquitto) on the server, and Home Assistant controls them through it.

```
iPhone widget ──HTTP──▶ Home Assistant ──MQTT──▶ Mosquitto ◀──Wi‑Fi── bulbs (OpenBeken)
        (at home: Wi‑Fi · away: Tailscale)
```

## What you need

- The home server, with Docker and Docker Compose.
- For flashing: a Linux machine with **Wi‑Fi**, Docker and NetworkManager. This can be the server, if it has Wi‑Fi, or a laptop booted from a Linux USB stick.
- The bulbs, still able to pair (factory software).

## 1. Home Assistant and Mosquitto

Copy the `homeserver` folder to the server, then:

```sh
cd homeserver
# Make the MQTT user the bulbs and Home Assistant log in with (it asks for a password):
docker compose run --rm mosquitto mosquitto_passwd -c /mosquitto/config/passwd bulbs
# Set your time zone in docker-compose.yml, then start both:
docker compose up -d
```

1. Open `http://<server-ip>:8123` and create your Home Assistant account.
2. Settings › Devices & Services › Add Integration › **MQTT**.
3. Broker: `localhost`, port `1883`, user `bulbs` and the password you just made.

## 2. Check the bulbs can be flashed

[tuya-cloudcutter](https://github.com/tuya-cloudcutter/tuya-cloudcutter) flashes Tuya bulbs over Wi‑Fi, without opening them.
It only works on some chips and firmware versions:

- Look up your bulb in the [device list](https://tuya-cloudcutter.github.io/). Search for "Merkury" and match the model on the box or base.
- If your exact model and firmware are listed, go ahead.
- If not, the bulb may still work with cloudcutter's "by firmware version" option.
- Newer firmware is patched against it. Those bulbs can only be flashed by opening them and soldering to the chip, or not at all if they use a chip OpenBeken doesn't support.

Flashing replaces the bulb's software. A failed flash can leave a bulb that doesn't work, so try one bulb first.

## 3. Flash OpenBeken

On the Linux machine with Wi‑Fi:

```sh
git clone https://github.com/tuya-cloudcutter/tuya-cloudcutter
cd tuya-cloudcutter
sudo ./tuya-cloudcutter.sh
```

1. Choose **flash 3rd party firmware**.
2. Pick your device (or its firmware version), then **OpenBeken**: OpenBK7231T or OpenBK7231N, whichever it offers.
3. When it asks, put the bulb in pairing mode: switch it off and on 3 times, until it blinks fast. If that doesn't work, do it 3 more times until it blinks slowly.
4. Follow the prompts until it says the flash is done.

## 4. Set up each bulb

1. The bulb now makes its own Wi‑Fi network, **OpenBeken_…**. Join it from your phone or laptop and open `http://192.168.4.1`.
2. **Config › Configure WiFi:** enter your home Wi‑Fi and save. The bulb restarts and joins it. Find its new address in your router's device list.
3. **Pins:** OpenBeken has to know which chip pins drive the LEDs.
   - In the bulb's **Web App › Flash** tab, it can usually read the bulb's original Tuya settings and apply them.
   - Otherwise, find your bulb in the [OpenBeken device templates](https://openbekeniot.github.io/webapp/devicesList.html).
4. **Config › Configure MQTT:**
   - Host: the server's IP
   - Port: `1883`
   - User: `bulbs`, with its password
   - Client topic: a short name like `bedroom`

   Save.
5. **Config › Home Assistant Configuration:** start Home Assistant Discovery. The bulb appears in Home Assistant as a light.

Rename each light in Home Assistant (for example `light.bedroom`). Those names are what you pick for each switch in GlassMotion.

## 5. Connect GlassMotion

1. In Home Assistant, open your profile › **Security** › Long-lived access tokens › **Create token**.
2. In GlassMotion › **Lights**, choose **Home Assistant**.
3. Enter the address `http://<server-ip>:8123` and paste the token.
4. Tap **Connect**.
5. Pick a light for each switch and write the labels.

The token is stored in the iPhone's Keychain, shared only with the widget.

## 6. Away from home (optional, free)

The widget can only reach the server when the phone can. At home on Wi‑Fi it just works. For anywhere else, use [Tailscale](https://tailscale.com):

```sh
# On the server:
curl -fsSL https://tailscale.com/install.sh | sh
sudo tailscale up
```

1. Install Tailscale on the iPhone too, signed in to the same account, and leave it on.
2. In GlassMotion, use the server's Tailscale address (`http://100.x.y.z:8123`) instead of the home one. It works on Wi‑Fi and away.

Nothing is opened to the internet.
