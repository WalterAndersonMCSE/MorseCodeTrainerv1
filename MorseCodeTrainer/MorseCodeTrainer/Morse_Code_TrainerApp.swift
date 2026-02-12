//
//  Morse_Code_TrainerApp.swift
//  Morse Code Trainer
//
//  Created by Walter on 2/12/26.
//

import SwiftUI
import CoreData

@main
struct Morse_Code_TrainerApp: App {
    let persistenceController = PersistenceController.shared

    var body: some Scene {
        WindowGroup {
            MorseTrainerView()
        }
    }
}
