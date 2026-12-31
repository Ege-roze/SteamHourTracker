import SwiftUI

extension Color {
    static let screen = Color(red: 0.046, green: 0.053, blue: 0.09)
    static let panel = Color(red: 0.095, green: 0.108, blue: 0.16)
    static let insetPanel = Color(red: 0.143, green: 0.157, blue: 0.22)
    static let muted = Color(red: 0.66, green: 0.69, blue: 0.78)
    static let ice = Color(red: 0.36, green: 0.94, blue: 0.80)
    static let lilac = Color(red: 0.72, green: 0.65, blue: 1.0)
}

// Landscapes and game tiles are drawn locally. No images are downloaded during a session.
struct Scenery: View {
    func ridge(_ heights: [Int], pines: [Int]) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 0, y: 180))
        let interval = 360.0 / Double(heights.count - 1)
        for step in 0..<120 {
            let x = Double(step * 3)
            let i = Int(x / interval)
            let slope = Double(heights[i + 1] - heights[i]) * (x / interval - Double(i))
            let y = (Double(heights[i]) + slope).rounded()
            p.addLine(to: CGPoint(x: x, y: y))
            p.addLine(to: CGPoint(x: x + 3, y: y))
        }
        p.addLine(to: CGPoint(x: 360, y: 180))
        p.closeSubpath()
        for n in pines {
            let x = Double(n)
            let h = Double(20 + (n * 19) % 49)
            let floor = x < 280 ? 174.0 : 162.0
            p.addRect(CGRect(x: x - 1, y: floor - h, width: 2, height: h))
            for j in 0..<14 {
                let w = 1.0 + Double(j / 4 * 2 + j % 4)
                p.addRect(CGRect(x: x - w, y: floor - h + h * Double(j) / 15, width: w * 2, height: h / 14 + 1))
            }
        }
        return p
    }

    var stars: Path {
        var p = Path()
        for i in 0..<56 {
            let x = Double(120 + (i * 59) % 234)
            let y = Double(6 + (i * i * 13 + 3 * i) % 88)
            p.addRect(CGRect(x: x, y: y, width: 1.4, height: 1.4))
            if i % 11 == 2 {
                p.addRect(CGRect(x: x - 2, y: y, width: 5, height: 1))
                p.addRect(CGRect(x: x, y: y - 2, width: 1, height: 5))
            }
        }
        return p
    }

    var sun: Path {
        var p = Path()
        for i in 0..<35 {
            if i > 19 && i % 3 == 0 { continue }
            let dy = Double(i * 2 - 34)
            let w = (1225 - dy * dy).squareRoot().rounded()
            p.addRect(CGRect(x: 263 - w, y: 79 + dy, width: 2 * w, height: 2.1))
        }
        return p
    }

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .topLeading) {
                LinearGradient(colors: [Color(red: 0.14, green: 0.1, blue: 0.32), Color(red: 0.48, green: 0.29, blue: 0.75),Color(red: 0.96, green: 0.48, blue: 0.68), .lilac], startPoint: .top, endPoint: .bottom)
                stars.fill(Color.white.opacity(0.8))
                sun.fill(LinearGradient(colors: [Color(red: 1, green: 0.94, blue: 0.73),Color(red: 1, green: 0.52, blue: 0.50)], startPoint: .top, endPoint: .bottom))
                ridge([110,118,95,109,90,103,75,96,115,95,81,58,83],pines: []).fill(Color(red:0.37,green:0.20,blue:0.62))
                ridge([147,123,118,99,113,88,103,125,119,134,108,91,92],pines: []).fill(Color(red:0.23,green:0.14,blue:0.43))
                ridge([119,112,124,124,130,108,122,146,158,138,121,121,108],pines:[155,174,180,191,199,207,218,230,241,270,282,291,307,317,331,344,355]).fill(Color(red:0.12,green:0.085,blue:0.26))
                ridge([145,132,138,127,128,130,145,157,168,160,141,131,120],pines:[133,157,166,184,194,202,214,223,254,283,299,310,325,339,351,359]).fill(Color(red:0.057,green:0.054,blue:0.157))
                LinearGradient(colors: [Color(red:0.105,green:0.093,blue:0.23),Color(red:0.105,green:0.093,blue:0.23).opacity(0.86),Color.clear,Color.clear],startPoint:.leading,endPoint:.trailing)
            }.frame(width:360,height:180)
            .scaleEffect(x:g.size.width / 360, y:g.size.height / 180, anchor:.topLeading)
        }.clipped().allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct Cover: View {
    let id: UInt32
    func pixels(_ rows: [String], _ ink: Character) -> Path {
        var path = Path()
        for (y,row) in rows.enumerated() {
            for (x,c) in row.enumerated() where c == ink {
                path.addRect(CGRect(x:Double(x)*3, y:Double(y)*3, width:3.1, height:3.1))
            }
        }
        return path
    }

    var sprite: [String] {
        switch id {
        case 730: return [
            "..............ww","............wwww","..........wwww..",".....xxxxx...w..",
            "....xxxxxxx.....","...xxxxxxxww....","...xxxxxxxxxx...","...xx..xxxx.....",
            "...xxxxxxxx.....","...xxxxxxxx.....","..xxxxxxx.x...xx","..xxxxxxxxxx.xxx",
            ".xxxxxxxx..xxxxx","xxxxxxxxxxxxxxx.","xxxx.x.xxxxxxx..","xxx.xxxxxxxxx...",
            "xxx.xxxxxxxx....","xxxxxxxxxxxx....","xxxxxxxxxxxxx...","xxxxxxxxxxxxxx.."]
        case 413150: return [
            "................","..ww............",".wwwww......ww..","...........wwwww",
            "................","......x.x.......",".....xrxrx......",".....xrrrxx.....",
            "..x..xwwwwx.....",".xwxxwwwwxwx....",".xwwwwwwwwwxy...",".xwwwwwwwwwyy...",
            "..xwwwwwwwrx....","..xwwwwwwwrx....","gg.xwwwwwxx.g.gg","ggggxxxxxggggggg",
            "gggggyggyggggggg","ggggyygyyggggggg","gggggggggggggggg","gggggggggggggggg"]
        case 1091500: return [
            "................",".............x..",".............x..","........x...xx..",
            "........x...xx..","....r...x...xx..","....x..xx..xxxx.","....xx.xx..xxxx.",
            ".x..xx.xx..xyxx.","xx..xx.xx..xxxx.","xx..xxxxxx.xxxx.","xxx.xxxyxx.xxxx.",
            "xxx.xxxxxx.xxxxx","xxxxxxxwxxxxxxxx","xxwxxxxwxxxwxxxx","xxxxxxxwx.xwxxxx",
            "xxxxxxx.x.xxxxxx","xxxxx..xx.xxxxxx","xxxx..xxx..xxxxx","xxx..xxxxx.xxxxx"]
        default: return []
        }
    }

    var body: some View {
        ZStack {
            if sprite.isEmpty {
                LinearGradient(colors:[.insetPanel,.lilac.opacity(0.5)],startPoint:.topLeading,endPoint:.bottomTrailing)
                Image(systemName:"gamecontroller.fill").foregroundStyle(Color.white)
            } else {
                let top = id == 413150 ? Color(red:0.22,green:0.60,blue:0.98) : (id == 730 ? Color.orange : Color.yellow)
                LinearGradient(colors:[top,id == 413150 ? .ice : Color(red:1,green:0.55,blue:0.12)],startPoint:.top,endPoint:.bottom)
                pixels(sprite, "g").fill(Color(red:0.36,green:0.75,blue:0.24))
                pixels(sprite, "x").fill(Color.screen)
                pixels(sprite, "w").fill(id == 1091500 ? Color.ice : Color.white)
                pixels(sprite, "y").fill(Color.orange)
                pixels(sprite, "r").fill(Color.red)
            }
        }.frame(width:48,height:60).clipShape(RoundedRectangle(cornerRadius:9))
        .accessibilityHidden(true)
    }
}

struct NightIcon: View {
    var body: some View {
        Path { path in
            path.move(to: CGPoint(x:11,y:2))
            path.addCurve(to:CGPoint(x:22,y:14),control1:CGPoint(x:7,y:9),control2:CGPoint(x:14,y:17))
            path.addCurve(to:CGPoint(x:11,y:2),control1:CGPoint(x:16,y:31),control2:CGPoint(x:-8,y:11))
            path.closeSubpath()
            path.move(to:CGPoint(x:18,y:1))
            for (x,y) in [(19,5),(23,6),(19,7),(18,11),(17,7),(13,6),(17,5)] {
                path.addLine(to:CGPoint(x:x,y:y))
            }
            path.closeSubpath()
        }.fill(Color.lilac).frame(width:24,height:24).accessibilityHidden(true)
    }
}
