# OVHcloud VPS Setup Guide

Set up a VPS on OVHcloud for running ACFS and coding agents.

---

## Provider Overview

**OVHcloud** is a European hosting provider with global presence and competitive pricing.

| Aspect | Details |
|--------|---------|
| **Recommended Tier** | VPS-4 (24GB RAM, ~$28/mo), the largest OVH VPS |
| **ACFS Target** | 48-64GB RAM; OVH's VPS range tops out below that, so pick Contabo for a full swarm |
| **Best For** | Small hosts only (about 4-6 standard agents on VPS-4) |
| **Signup** | [us.ovhcloud.com](https://us.ovhcloud.com/vps/) |

### Pros
- Very competitive pricing
- European data centers (GDPR compliance)
- Good network performance
- No hidden fees

### Cons
- Control panel can be complex
- Support response can be slow
- Some features require technical knowledge

---

## Step 1: Create an Account

1. Go to [ovhcloud.com](https://www.ovhcloud.com)
2. Click "Sign up" or "Create an account"
3. Complete identity verification

---

## Step 2: Navigate to VPS Section

1. Log into the OVH Control Panel
2. Click "Bare Metal Cloud" in the top menu
3. Select "VPS" from the sidebar

---

## Step 3: Choose Your VPS Plan

| Plan | vCore | RAM | Storage | Month to month | 12-month term |
|------|-------|-----|---------|----------------|---------------|
| **VPS-4** | 8 | 24GB | 200GB NVMe | $27.50/mo | $23.37/mo |
| VPS-3 | 6 | 12GB | 100GB NVMe | $14.50/mo | $12.32/mo |

**Recommended**: VPS-4, the largest VPS OVH sells. Both plans are below the 48GB ACFS
recommendation: VPS-4 suits about 4-6 standard agents, and VPS-3 only trying ACFS with
1-2 agents. Choose Contabo (Cloud VPS 12/16) for 48-64GB. OVH advertises the price with a
12-month term. These US prices are from December 2026 and mirror `apps/web/lib/vpsProviders.ts`.

If the order page shows the plan in gray, it's sold out: on December 28, 2026, only VPS-2 (8GB)
was left in the US. Choose Contabo then.

---

## Step 4: Select Operating System

1. Choose **Ubuntu 26.04 LTS**
2. Leave other options at defaults

---

## Step 5: Choose Password Authentication

For the ACFS beginner flow, use password authentication for the first login and let the installer handle SSH keys.

1. If the order form asks how you want to sign in, choose **Password**
2. Skip the SSH key section for now

You don't set a root password at OVH. The email about your new server names the user, `ubuntu`, and links to a temporary password. Keep both for Step 9.

ACFS keeps using that `ubuntu` user. After the installation it either sets up SSH key access automatically or prints the exact follow-up command to run.

---

## Step 6: Choose Data Center Location

Select a location closest to you:
- **US East** or **US West**: good defaults for users in North America
- **Canada**: good default for users in Canada
- **EU**: good default for users in Europe
- **Asia**: use only if it is close to you or your users

---

## Step 7: Complete the Order

1. Review your configuration
2. Accept terms of service
3. Complete payment

Your VPS will be provisioned within minutes.

---

## Step 8: Find Your IP Address

After provisioning:

1. Go to "Bare Metal Cloud" > "VPS"
2. Click on your new VPS
3. Copy the **IPv4 address**

---

## Step 9: Connect via SSH

OVH turns off signing in as root, so connect as `ubuntu`:

```bash
ssh ubuntu@YOUR_IP_ADDRESS
```

Use the temporary password from the email. The first time, you have to replace it, and then the connection closes. That's normal: run the same command again and sign in with your new password.

Then become root before installing:

```bash
sudo -i
```

If `sudo -i` asks for a password, enter the one of the `ubuntu` Linux account, not the one of your OVH account. If your email names another user, use that name instead of `ubuntu`.

---

## OVH-Specific Notes

### Default User
OVH names the first user after the operating system, so on Ubuntu it's `ubuntu`, and root is disabled ([OVH's guide](https://docs.ovhcloud.com/en/guides/bare-metal-cloud/virtual-private-servers/starting-with-a-vps)). ACFS still has to be installed from a root shell, so run `sudo -i` before starting the installer.

### Firewall
OVH has a basic firewall in the control panel. For most setups, the default configuration works fine.

### Reboot After Updates
After running `apt upgrade`, reboot the VPS:
```bash
sudo reboot
```

### Support
- Knowledge Base: [help.ovhcloud.com](https://help.ovhcloud.com)
- Community Forum: [community.ovh.com](https://community.ovh.com)

---

## Next Step

Once connected as root, run the ACFS installer:

```bash
curl -fsSL https://raw.githubusercontent.com/Dicklesworthstone/agentic_coding_flywheel_setup/main/install.sh | bash -s -- --yes --mode vibe
```

When the installer finishes, follow its reconnect command for the `ubuntu` user. If it prints an SSH-key follow-up warning, run the printed command from your local machine once, then reconnect with the ACFS SSH key.

---

*This guide is text-only on purpose: provider consoles change often and screenshots go stale
silently. If a button label differs from the one named above, look for the closest equivalent;
the plan, Ubuntu 26.04 LTS image, and authentication choices are what matter.*
