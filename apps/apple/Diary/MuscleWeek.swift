enum MapPeriod: Equatable {
    case week
    case day(Int)
}

/// A fixed demo fixture for March 22–28, 2026; independent of the user's diary.
/// Summaries use the peak daily activation, not a sum of ordinal intensity levels.
enum MuscleWeek {
    private struct Exercise {
        let day: Int
        let name: String
        let detail: String
        let activation: [MapMuscle: Int]

        init(_ day: Int, _ name: String, _ detail: String, _ activation: [MapMuscle: Int]) {
            self.day = day
            self.name = name
            self.detail = detail
            self.activation = activation
        }
    }

    private static let exercises = [
        Exercise(23, "Dumbbell Lateral Raises", "3 sets of 20 lb × 15", [.sideDelts: 3]),
        Exercise(23, "Bench Press", "4 sets of 135 lb × 8", [.chest: 4, .frontDelts: 3, .triceps: 2]),
        Exercise(24, "Lat Pulldowns", "4 sets of 100 lb × 10", [.lats: 4, .biceps: 2]),
        Exercise(24, "Face Pulls", "3 sets of 30 lb × 15", [.rearDelts: 3, .traps: 2]),
        Exercise(26, "Cable Crunches", "3 sets of 80 lb × 12", [.abs: 4, .obliques: 3]),
        Exercise(26, "Hanging Leg Raises", "3 sets × 10", [.abs: 3]),
        Exercise(26, "Hammer Curls", "3 sets of 35 lb × 10", [.biceps: 3]),
        Exercise(26, "Reverse Barbell Curls", "3 sets of 55 lb × 12", [.forearms: 2]),
        Exercise(26, "Rope Pushdowns", "3 sets of 40 lb × 12", [.triceps: 3]),
        Exercise(26, "Seated Calf Raises", "3 sets of 70 lb × 12", [.calves: 2]),
        Exercise(27, "Dumbbell Shrugs", "4 sets of 65 lb × 12", [.traps: 4, .forearms: 3]),
        Exercise(27, "Back Extensions", "3 sets × 15", [.lowerBack: 3, .glutes: 1]),
        Exercise(28, "Back Squats", "4 sets of 225 lb × 6", [.quadriceps: 3, .adductors: 3, .glutes: 2, .abs: 2, .obliques: 2]),
        Exercise(28, "Romanian Deadlifts", "4 sets of 175 lb × 8", [.hamstrings: 4, .lowerBack: 2]),
        Exercise(28, "Standing Calf Raises", "4 sets of 100 lb × 15", [.calves: 4])
    ]

    private static func records(_ muscle: MapMuscle, _ period: MapPeriod) -> [Exercise] {
        exercises.filter { exercise in
            guard exercise.activation[muscle] != nil else { return false }
            if case let .day(day) = period { return exercise.day == day }
            return true
        }
    }

    static func load(_ muscle: MapMuscle, in period: MapPeriod) -> Int {
        records(muscle, period).compactMap { $0.activation[muscle] }.max() ?? 0
    }

    static func rows(_ muscle: MapMuscle, in period: MapPeriod) -> [(name: String, detail: String)] {
        records(muscle, period).map { exercise in
            guard period == .week else { return (exercise.name, exercise.detail) }
            // Snapshot labels shown in the clip; keep the demo independent of the system clock.
            let recency = switch exercise.day {
            case 23: "3 days ago"
            case 24: "2 days ago"
            case 26: "Thursday"
            case 27: "Friday"
            default: "today"
            }
            return (exercise.name, "\(exercise.detail) · \(recency)")
        }
    }

    static func suggestions(_ muscle: MapMuscle, in period: MapPeriod) -> [String] {
        let options = switch muscle {
        case .abs: ["Ab Wheel Rollouts", "Planks", "Cable Crunches"]
        case .forearms: ["Wrist Curls", "Farmer’s Walks", "Reverse Barbell Curls"]
        case .sideDelts: ["Cable Lateral Raises", "Upright Rows", "Dumbbell Lateral Raises"]
        case .biceps: ["Barbell Curls", "Hammer Curls", "Incline Dumbbell Curls", "Preacher Curls"]
        case .quadriceps: ["Leg Press", "Bulgarian Split Squats", "Leg Extensions", "Back Squats"]
        case .traps: ["Dumbbell Shrugs", "Rack Pulls", "Face Pulls"]
        case .frontDelts: ["Arnold Press", "Front Raises", "Overhead Press"]
        case .rearDelts: ["Reverse Flyes", "Face Pulls", "Rear Delt Rows"]
        case .chest: ["Incline Press", "Push-Ups", "Cable Flyes"]
        case .triceps: ["Overhead Extensions", "Dips", "Rope Pushdowns"]
        case .obliques: ["Side Planks", "Cable Woodchops", "Pallof Press"]
        case .lats: ["Pull-Ups", "Lat Pulldowns", "Dumbbell Rows"]
        case .lowerBack: ["Bird Dogs", "Back Extensions", "Good Mornings"]
        case .glutes: ["Hip Thrusts", "Step-Ups", "Glute Bridges"]
        case .adductors: ["Copenhagen Planks", "Sumo Squats", "Side Lunges"]
        case .hamstrings: ["Leg Curls", "Romanian Deadlifts", "Nordic Curls"]
        case .calves: ["Donkey Calf Raises", "Seated Calf Raises", "Standing Calf Raises"]
        }
        let completed = Set(records(muscle, period).map(\.name))
        return options.filter { !completed.contains($0) }
    }
}
