import { DATA_DISCLAIMER } from '@iccp/shared';

export default function AboutPage() {
  return (
    <article className="max-w-3xl">
      <h1 className="text-2xl font-semibold">数据说明</h1>
      <p className="mt-3 text-sm">{DATA_DISCLAIMER}</p>
      <h2 className="mt-6 font-semibold">数据来源</h2>
      <ul className="mt-2 list-disc space-y-1 pl-5 text-sm">
        <li>授权代理库存 / 阶梯价 / 工厂交期：Nexar（Octopart）GraphQL API</li>
        <li>中国市场报价：CSV 导入，或用户自行开启的立创商城公开接口</li>
        <li>汇率：Frankfurter（ECB 数据，MIT 开源）</li>
        <li>搜索热度：本站自有埋点，90 天指数衰减</li>
      </ul>
      <h2 className="mt-6 font-semibold">热度计算口径（公开）</h2>
      <pre className="mt-2 overflow-x-auto rounded bg-slate-100 p-3 text-xs dark:bg-slate-800">{`hot = 0.40×归一化(90天衰减搜索量)
    + 0.20×归一化(中国市场报价条数)
    + 0.15×归一化(授权代理合计库存)
    + 0.15×归一化(价格波动率)
    + 0.10×厂牌先验权重`}</pre>
      <h2 className="mt-6 font-semibold">隐私</h2>
      <p className="mt-2 text-sm">
        公开行情无需账号。原关注清单、监控规则、询价备忘保存在浏览器 localStorage 中；
        公开搜索埋点仅记录关键词与 IP 的不可逆哈希前 16 位，用于防刷与热度统计。库存工作台独立账号的主动提交数据默认私有，只有用户开启明确授权才向运营管理员共享。详见 /ic-workspace/index.html?view=privacy。
      </p>
    </article>
  );
}
