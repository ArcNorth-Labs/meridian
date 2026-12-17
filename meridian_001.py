"""Meridian 001 ｜ 一天能改变整个月的结果吗？
数据来自 Nasdaq, Inc.，经圣路易斯联储 FRED 发布，系列 NASDAQ100。
https://fred.stlouisfed.org/data/NASDAQ100
仅计算指数价格变化，不含分红、利息、费用和税费。Python 3.8+，可离线运行。
"""
import sys
from math import isclose, prod
from statistics import median

MONTH = 4  # 改成 3 再运行，或用命令 python3 meridian_001.py 3

# 2025 年的日期和收盘点位，228 代表 2 月 28 日。首日用于计算 3 月首日收益。
prices = [
    (228, 20884.41), (303, 20425.58), (304, 20352.53), (305, 20628.46), 
    (306, 20052.63), (307, 20201.37), (310, 19430.95), (311, 19376.96), 
    (312, 19596.02), (313, 19225.48), (314, 19704.64), (317, 19812.24), 
    (318, 19483.36), (319, 19736.66), (320, 19677.61), (321, 19753.97), 
    (324, 20180.44), (325, 20287.83), (326, 19916.99), (327, 19798.62), 
    (328, 19281.40), (331, 19278.45), (401, 19436.42), (402, 19581.78), 
    (403, 18521.48), (404, 17397.70), (407, 17430.68), (408, 17090.40), 
    (409, 19145.06), (410, 18343.57), (411, 18690.05), (414, 18796.02), 
    (415, 18830.23), (416, 18257.64), (417, 18258.09), (421, 17808.30), 
    (422, 18276.41), (423, 18693.26), (424, 19214.40), (425, 19432.56), 
    (428, 19427.29), (429, 19544.95), (430, 19571.02)
]

def study(month):
    # 比较相邻交易日，保留当月的每日收益（含月初首个交易日）。
    daily = {day % 100: price / prev - 1
             for (_, prev), (day, price) in zip(prices, prices[1:])
             if day // 100 == month}

    def compound(skip=None):
        # 缺席日从前收盘到当日收盘收益为零，其他日期复利累乘。
        return prod(1 + r for day, r in daily.items() if day != skip) - 1

    full = compound()
    start = max(d for d, p in prices if d // 100 < month)
    end = max(d for d, p in prices if d // 100 == month)
    assert isclose(full, dict(prices)[end] / dict(prices)[start] - 1, abs_tol=1e-12)
    print(f"Meridian 001  /  纳斯达克100  /  2025 年 {month} 月  /  {len(daily)} 个交易日")
    print(f"全月持有  {full:+.2%}")
    best, worst = max(daily, key=daily.get), min(daily, key=daily.get)
    for label, day in [("最好", best), ("最差", worst)]:
        print(f"缺席{label}一天（{day} 日，日涨跌 {daily[day]:+.2%}）  全月 {compound(day):+.2%}")
    cases = [compound(day) for day in daily]
    print(f"逐日尝试缺席一天，月收益中位数 {median(cases):+.2%}")
    print(f"其中 {sum(v * full < 0 for v in cases)} 种情形使月收益正负翻转。")
    print("最好和最差日期是事后选出的。两个单月仅供练习，无法据此预测择时效果。")
    print("复盘题：换一个月，缺席最好一天还能改变整月的盈亏方向吗？")


if __name__ == "__main__":
    if len(sys.argv) > 2 or (len(sys.argv) == 2 and sys.argv[1] not in ("3", "4")):
        raise SystemExit("用法：python3 meridian_001.py 4 或 python3 meridian_001.py 3")
    study(int(sys.argv[1]) if len(sys.argv) == 2 else MONTH)
