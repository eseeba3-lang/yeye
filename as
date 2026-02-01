import os
import asyncio
import requests
from dotenv import load_dotenv
from solana.rpc.async_api import AsyncClient
from solana.rpc.websocket_api import connect
from solders.keypair import Keypair
from solders.pubkey import Pubkey
from solders.system_program import transfer, TransferParams
from solders.transaction import Transaction

# Load hidden settings from .env
load_dotenv()
DEST_ADDR = Pubkey.from_string(os.getenv("DESTINATION_ADDR"))
key_bytes = list(map(int, os.getenv("PRIVATE_KEY").split(',')))
SENDER = Keypair.from_bytes(key_bytes)

# --- Updated Config ---
MIN_USD = 1.0          # Trigger at $1.00
RESERVE_SOL = 0.0015   # Amount to ALWAYS leave in wallet
# ----------------------

RPC = "https://api.mainnet-beta.solana.com"
WSS = "wss://api.mainnet-beta.solana.com"

def get_sol_price():
    try:
        url = "https://api.jup.ag/price/v2?ids=So11111111111111111111111111111111111111112"
        return float(requests.get(url).json()['data']['So11111111111111111111111111111111111111112']['price'])
    except: return 0.0

async def sweep():
    async with AsyncClient(RPC) as client:
        async with connect(WSS) as websocket:
            await websocket.account_subscribe(SENDER.pubkey())
            print(f"📡 Bot Active: {SENDER.pubkey()}")
            print(f"⚙️ Target: >${MIN_USD} | Keeping: {RESERVE_SOL} SOL")

            async for msg in websocket:
                # 1. Check current balance
                bal_lamports = (await client.get_balance(SENDER.pubkey())).value
                sol_balance = bal_lamports / 10**9
                
                # 2. Check USD Value
                price = get_sol_price()
                usd_total = sol_balance * price
                
                print(f"🔔 Activity! Wallet has {sol_balance:.5f} SOL (${usd_total:.2f})")

                # 3. Decision Logic
                # We only sweep if:
                # a) The USD value is >= $1.00
                # b) There is more than 0.0015 SOL in the wallet
                if usd_total >= MIN_USD and sol_balance > RESERVE_SOL:
                    # Calculate lamports to send: (Total - Reserve)
                    # 1 SOL = 1,000,000,000 lamports
                    reserve_lamports = int(RESERVE_SOL * 10**9)
                    sweep_amount = bal_lamports - reserve_lamports
                    
                    if sweep_amount > 5000: # Ensure enough for tx fee
                        print(f"🚀 Sweeping {sweep_amount / 10**9:.5f} SOL...")
                        
                        blockhash = (await client.get_latest_blockhash()).value.blockhash
                        ix = transfer(TransferParams(
                            from_pubkey=SENDER.pubkey(),
                            to_pubkey=DEST_ADDR,
                            lamports=sweep_amount - 5000 # Subtract fee from the sweep
                        ))
                        
                        tx = Transaction().add(ix)
                        tx.recent_blockhash = blockhash
                        
                        try:
                            res = await client.send_transaction(tx, SENDER)
                            print(f"✅ Sent! Signature: {res.value}")
                        except Exception as e:
                            print(f"❌ Error during transfer: {e}")
                else:
                    reason = "Too low USD value" if usd_total < MIN_USD else "Balance <= Reserve"
                    print(f"💤 Sleeping: {reason}")

if __name__ == "__main__":
    asyncio.run(sweep())
