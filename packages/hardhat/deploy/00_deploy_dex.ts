import { parseEther } from "viem";
import { artifacts, deployScript } from "../rocketh/deploy.js";

// Local testing only: the burner wallet that receives 10 BAL to try the UI.
const LOCAL_FRONTEND_ADDRESS = "0x4Dd04FD6e31236e08851053406B1f4C42a22C1ee";

/**
 * Deploys "Balloons" and "DEX", then seeds the pool with initial liquidity.
 */
export default deployScript(
  async env => {
    const { deployer } = env.namedAccounts;
    const chainId = Number(await env.network.provider.request({ method: "eth_chainId" }));
    const isLocal = chainId === 31337;

    // Public RPC nodes can lag a few seconds behind the latest block
    const waitForRpc = () => new Promise(resolve => setTimeout(resolve, isLocal ? 0 : 20_000));

    const balloons = await env.deploy("Balloons", {
      account: deployer,
      artifact: artifacts.Balloons,
      args: [],
    });

    if (balloons.newlyDeployed) await waitForRpc();

    const dex = await env.deploy("DEX", {
      account: deployer,
      artifact: artifacts.DEX,
      args: [balloons.address],
    });

    if (dex.newlyDeployed) await waitForRpc();

    // Safe to rerun: the pool is only seeded once
    const totalLiquidity = await env.read(dex, { functionName: "totalLiquidity" });
    if (totalLiquidity > 0n) {
      console.log("DEX is already initialized, skipping init");
      return;
    }

    if (isLocal) {
      await env.execute(balloons, {
        functionName: "transfer",
        args: [LOCAL_FRONTEND_ADDRESS, parseEther("10")],
        account: deployer,
      });
    }

    // Testnet ETH is scarce, so seed the pool with less on live networks (same 1:1 ratio)
    const initialAmount = parseEther(isLocal ? "5" : "0.003");
    const allowance = await env.read(balloons, { functionName: "allowance", args: [deployer, dex.address] });
    if (allowance < initialAmount) {
      await env.execute(balloons, {
        functionName: "approve",
        args: [dex.address, initialAmount],
        account: deployer,
      });
      await waitForRpc();
    } else {
      console.log("DEX is already approved, skipping approve");
    }

    await env.execute(dex, {
      functionName: "init",
      args: [initialAmount],
      value: initialAmount,
      account: deployer,
    });
    console.log("DEX initialized with", isLocal ? "5" : "0.003", "ETH and the same amount of BAL");
  },
  { tags: ["Balloons", "DEX"] },
);
