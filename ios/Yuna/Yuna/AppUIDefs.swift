

import UIKit
import Foundation
import SwiftUI



extension CGFloat {
    
    static var fontSizeFactor: CGFloat
    {
        return 1.0
    }
    
    static var extraLargeFontSize: CGFloat
    {
        return 22 * .fontSizeFactor
    }
    
    static var largeFontSize: CGFloat
    {
        return 20 * .fontSizeFactor
    }
    
    static var titleFontSize: CGFloat
    {
        return 18 * .fontSizeFactor
    }
    
    static var defaultFontSize: CGFloat
    {
        return 16 * .fontSizeFactor
    }
    
    static var smallFontSize: CGFloat
    {
        return 14 * .fontSizeFactor
    }
    
    static var extraSmallFontSize: CGFloat
    {
        return 12 * .fontSizeFactor
    }
    
    static var smallestFontSize: CGFloat
    {
        return 10 * .fontSizeFactor
    }
}


extension UIFont {
    
    // Light font (ince)
    static func lightFont(ofSize fontSize: CGFloat) -> UIFont {
        return UIFont.systemFont(ofSize: fontSize, weight: .light)
    }
    
    // Regular font (normal)
    static func regularFont(ofSize fontSize: CGFloat) -> UIFont {
        return UIFont.systemFont(ofSize: fontSize, weight: .regular)
    }
    
    // Medium font (orta)
    static func mediumFont(ofSize fontSize: CGFloat) -> UIFont {
        return UIFont.systemFont(ofSize: fontSize, weight: .medium)
    }
    
    // Bold font (kalın)
    static func boldFont(ofSize fontSize: CGFloat) -> UIFont {
        return UIFont.systemFont(ofSize: fontSize, weight: .bold)
    }
}

extension Color
{
    // bg colors
    static var appBackgroundColor: Color
    {
        return Color.init(red: 26.0/255.0, green: 28.0/255.0, blue: 36.0/255.0)
    }
    
  
    static var SellColor1: Color
    {
        return  Color.init(red: 111/255.0, green: 166/255.0, blue: 234/255.0)
    }
    
    static var SellColor2: Color
    {
        return  Color.init(red: 168/255.0, green: 255/255.0, blue: 230/255.0)
    }
    
    static var SellColor3: Color
    {
        return  Color.init(red: 233/255.0, green: 254/255.0, blue: 247/255.0)
    }
    
    static var MidSellColor: Color
    {
        return  Color.init(red: 140/255.0, green: 211/255.0, blue: 232/255.0)
    }
    
    
    
    // dark and light font colors
    static var DefaultFontColor: Color
    {
        return Color.init(red: 1.0, green: 1.0, blue: 1.0)
   }
    
    static var NavigationFontColor: Color
    {
        return Color.init(red: 228.0/255.0, green: 228.0/255.0, blue: 228.0/255.0)
    }
    
    
    
    static var SecondaryFontColor: Color
    {
        return Color.init(red: 32.0/255.0, green: 32.0/255.0, blue: 32.0/255.0)
    }
   
    static var ThirdFontColor: Color
    {
        return Color.init(red: 160.0/255.0, green: 160.0/255.0, blue: 160.0/255.0)
    }
    
    static var ForthFontColor: Color
    {
        return Color.init(red: 210.0/255.0, green: 210.0/255.0, blue: 210.0/255.0)
    }
    
    static var SelectionColor: Color
    {
        return Color.init(red: 255.0/255.0, green: 215.0/255.0, blue: 77.0/255.0)
    }
   
    static var avmixOptions: UIColor
    {
        return  UIColor.init(red: 20.0 / 255.0, green: 122.0 / 255.0, blue: 173.0 / 255.0, alpha: 1.0)
    }
    
    static var avmixOptionsSelected: UIColor
    {
        return  UIColor.init(red: 0.0 / 255.0, green: 202.0 / 255.0, blue: 255.0 / 255.0, alpha: 1.0)
    }
   
    // gray Line Colors
    static var avmixLine: UIColor
    {
        return UIColor.init(red: 98.0/255.0, green: 99.0/255.0, blue: 106.0/255.0, alpha: 1.0)
    }
    
    static var avmixLightLine: UIColor
    {
        return UIColor.init(red: 148.0/255.0, green: 149.0/255.0, blue: 158.0/255.0, alpha: 1.0)
    }
    
    static var avmixExtraLightLine: UIColor
    {
        return UIColor.init(red: 198.0/255.0, green: 200.0/255.0, blue: 210.0/255.0, alpha: 1.0)
    }

    static var avmixDarkLine: UIColor
    {
        return UIColor.init(red: 48.0/255.0, green: 49.0/255.0, blue: 43.0/255.0, alpha: 1.0)
    }
}
