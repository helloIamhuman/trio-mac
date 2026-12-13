import Foundation
import CoreGraphics
@main struct Verify {
 static func main() {
  var checks=0
  for kind in SplitKind.allCases {
    for size in [CGSize(width:1512,height:870),CGSize(width:1250,height:724),CGSize(width:941,height:592)] {
     for drag:CGFloat in [-0.6,-0.14,0,0.19,0.9] {
      var item=Arrangement();item.layout(kind);item.rotate();item.assign("DeepSeek",to:0)
      item.adjust(grip:0,amount:drag);item.adjust(grip:1,amount:-drag)
      let dynamic=item.inWindow(size).plan(size)
      assert(dynamic.slots.allSatisfy{$0.width>=227 && $0.height>=161})
      let p=item.plan(size)
      assert(p.slots.count==kind.count && Set(item.selected).count==kind.count)
      let all=p.slots+p.grips.map(\.rect)
      var area:CGFloat=0
      for (i,x) in all.enumerated(){
        assert(CGRect(origin:.zero,size:size).contains(x) && x.width>0 && x.height>0)
        area+=x.width*x.height
        for y in all.dropFirst(i+1) {let z=x.intersection(y);assert(z.isNull || z.width*z.height==0)}
      }
      assert(abs(area-size.width*size.height)<0.1)
      assert(item.fitted(size:size,mins:p.slots.map{_ in CGSize(width:10,height:10)}) != nil)
      assert(item.fitted(size:size,mins:p.slots.map{_ in CGSize(width:4800,height:3000)}) == nil)
      checks+=1
     }
    }
  }
  let pair=Arrangement().fitted(size:CGSize(width:1512,height:800),mins:[CGSize(width:810,height:500),CGSize(width:680,height:600)])!
  assert(pair.a>0.53)
  print("Passed",checks,"layout cases plus unequal native minimums")
 }
}
