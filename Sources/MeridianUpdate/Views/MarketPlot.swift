import SwiftUI

struct PlotLine {
    let color: Color
    let points: [Double]
}

struct MarketPlot: View {
    let days: [String]
    var candles: [Bar] = []
    var lines: [PlotLine] = []
    var highlight: Int? = nil
    @Binding var cursor: Int?
    @Environment(\.colorScheme) private var scheme

    private var isPrice: Bool { !candles.isEmpty }
    private let margin = 84.0
    private var limits: (Double,Double) {
        let bottom = isPrice ? candles.map(\.low).min()! : min(0,lines.compactMap { $0.points.min() }.min()!)
        let top = isPrice ? candles.map(\.high).max()! : max(0,lines.compactMap { $0.points.max() }.max()!)
        let pad = max((top-bottom)*0.075, isPrice ? top*0.0005 : 0.0001)
        return (bottom-pad,highlight == nil ? top+pad : 0)
    }

    var body: some View {
        let (lo,hi) = limits
        GeometryReader { geometry in
            let width = max(1,geometry.size.width-margin)
            let step = width / Double(days.count)
            let hasVolume = isPrice && candles.contains { ($0.volume ?? 0) > 0 }
            let height = max(60,geometry.size.height-34)
            let topHeight = hasVolume ? height*0.78 : height
            let active = cursor.flatMap { days.indices.contains($0) ? $0 : nil }
            Canvas { ctx, size in
                let textColor: Color = scheme == .dark ? .white : .black
                let rule = textColor.opacity(0.11)
                func x(_ i: Int) -> Double { (Double(i)+0.5)*step }
                func y(_ v: Double) -> Double { 10 + topHeight*(hi-v)/(hi-lo) }
                func stroke(_ a: CGPoint, _ b: CGPoint, _ color: Color, _ w: Double = 1, dash: [CGFloat] = []) {
                    var p = Path()
                    p.move(to:a); p.addLine(to:b)
                    ctx.stroke(p,with:.color(color),style:.init(lineWidth:w,dash:dash))
                }
                func label(_ value: String, _ px: Double, _ py: Double, _ anchor: UnitPoint = .leading) {
                    ctx.draw(Text(value).font(.system(size:11,design:.monospaced)).foregroundColor(textColor.opacity(0.64)),
                             at:CGPoint(x:px,y:py),anchor:anchor)
                }
                let ticks = min(days.count, max(2,Int(width/123)))
                for i in 0..<ticks {
                    let n = (days.count-1)*i/max(1,ticks-1)
                    let px = x(n)
                    stroke(.init(x:px,y:10),.init(x:px,y:height+10),rule.opacity(0.55))
                    label(days[n],px,height+25,i == 0 ? .leading : (i == ticks-1 ? .trailing : .center))
                }
                let levels = topHeight > 250 ? 5 : 4
                for i in 0...levels {
                    let v = hi - Double(i)*(hi-lo)/Double(levels)
                    let py = y(v)
                    stroke(.init(x:0,y:py),.init(x:width,y:py),rule)
                    label(isPrice ? Ink.price(v) : String(format:"%.2f%%",100*v),width+9,py)
                }

                if isPrice {
                    let bodyWidth = min(30,max(1.3,step*0.68))
                    let maxVolume = candles.compactMap(\.volume).max() ?? 0
                    if hasVolume {
                        stroke(.init(x:0,y:topHeight+22),.init(x:width,y:topHeight+22),rule)
                        label("成交量",width+9,height+2)
                    }
                    for (i,b) in candles.enumerated() {
                        let color = b.close >= b.open ? Ink.up : Ink.down
                        let px = x(i)
                        stroke(.init(x:px,y:y(b.high)),.init(x:px,y:y(b.low)),color,1)
                        let rect = CGRect(x:px-bodyWidth/2,y:min(y(b.open),y(b.close)),
                                          width:bodyWidth,height:max(1,abs(y(b.close)-y(b.open))))
                        ctx.fill(Path(rect),with:.color(color))
                        if hasVolume, let v = b.volume, v > 0 {
                            let h = (height-topHeight-14)*v/maxVolume
                            ctx.fill(Path(CGRect(x:px-bodyWidth/2,y:height+10-h,width:bodyWidth,height:h)),
                                     with:.color(color.opacity(0.48)))
                        }
                    }
                    let closeY = y(candles.last!.close)
                    stroke(.init(x:0,y:closeY),.init(x:width,y:closeY),textColor.opacity(0.32),dash:[3,4])
                } else {
                    stroke(.init(x:0,y:y(0)),.init(x:width,y:y(0)),textColor.opacity(0.32),dash:[4,4])
                    for line in lines {
                        var path = Path()
                        for (i,value) in line.points.enumerated() {
                            let at = CGPoint(x:x(i),y:y(value))
                            if i == 0 { path.move(to:at) } else { path.addLine(to:at) }
                        }
                        if lines.count == 1 {
                            var area = path
                            area.addLine(to:CGPoint(x:x(days.count-1),y:y(0)))
                            area.addLine(to:CGPoint(x:x(0),y:y(0)))
                            area.closeSubpath()
                            ctx.fill(area,with:.color(line.color.opacity(0.10)))
                        }
                        ctx.stroke(path,with:.color(line.color),style:.init(lineWidth:1.9,lineJoin:.round))
                        let i = active ?? highlight ?? (days.count-1)
                        let dot = CGRect(x:x(i)-4,y:y(line.points[i])-4,width:8,height:8)
                        ctx.fill(Path(ellipseIn:dot),with:.color(line.color))
                        ctx.stroke(Path(ellipseIn:dot),with:.color(Color(nsColor:.windowBackgroundColor)),lineWidth:1.3)
                    }
                }
                if let i = active {
                    stroke(.init(x:x(i),y:6),.init(x:x(i),y:height+10),textColor.opacity(0.55),dash:[3,3])
                    if isPrice {
                        let py = y(candles[i].close)
                        stroke(.init(x:0,y:py),.init(x:width,y:py),textColor.opacity(0.52),dash:[3,3])
                    }
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let pt):
                    cursor = pt.x <= width ? min(days.count-1,max(0,Int(pt.x/step))) : nil
                case .ended: cursor = nil
                }
            }
            .onTapGesture(coordinateSpace:.local) { pt in
                cursor = min(days.count-1,max(0,Int(pt.x/step)))
            }
        }
        .frame(minHeight:165)
    }
}
