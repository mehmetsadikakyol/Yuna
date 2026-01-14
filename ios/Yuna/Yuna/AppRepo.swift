//
//  AppRepo.swift
//  Yuna
//
//
//

import SwiftUI

class AppRepo {
    static var priceWeekly: String = ""
    static var priceYearly: String = ""
    
    static var priceWeeklyDirect: String = ""
    static var priceYearlyDirect: String = ""
    
    static var priceTrialWeekly: String = ""
    static var priceTrialYearly: String = ""
    
    static var purchaseWeekly: String = ""
    static var purchaseWeeklyDirect: String = ""
    
    static var purchaseYearly: String = ""
    static var purchaseYearlyDirect: String = ""
    

    public static func checkFixed() -> Bool
    {
           //Ref date
        let dateFormatter = DateFormatter()
        dateFormatter.locale = Locale(identifier: "en_US_POSIX")
        dateFormatter.dateFormat = "MM/dd/yyyy"
           
           
        //Get calendar
        let calendar = NSCalendar.current
           
        //Get just MM/dd/yyyy from current date
        let flags: Set<Calendar.Component> = [Calendar.Component.day, Calendar.Component.month, Calendar.Component.year]
        let components = calendar.dateComponents(flags, from: Date())
           
        // subat 9
        if let today = calendar.date(from: components), let someDate = dateFormatter.date(from: "02/09/2026"), someDate.timeIntervalSince(today).sign == .minus {
            return true
        } else {
            return false
        }
    }
    

}

